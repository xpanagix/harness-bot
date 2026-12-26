import 'package:flutter_test/flutter_test.dart';
import 'package:star_bot_app/core/network/api_models.dart';
import 'package:star_bot_app/features/chat/domain/chat_models.dart';
import 'package:star_bot_app/features/chat/domain/chat_reducer.dart';

EventFrame frame(String type, Map<String, dynamic> data, {int? seq}) {
  return EventFrame(seq: seq, type: type, ts: '', data: data);
}

void main() {
  test('token frames stream into one assistant draft', () {
    final state = ChatViewState();

    ChatReducer.applyFrame(
      state,
      frame('token', {'kind': 'reasoning', 'text': '先想一下'}, seq: 1),
    );
    ChatReducer.applyFrame(
      state,
      frame('token', {'kind': 'content', 'text': '你好'}, seq: 2),
    );
    ChatReducer.applyFrame(
      state,
      frame('token', {'kind': 'content', 'text': '，世界'}, seq: 3),
    );

    expect(state.messages, hasLength(1));
    expect(state.messages.single.role, MessageRole.assistant);
    expect(state.messages.single.reasoning, '先想一下');
    expect(state.messages.single.content, '你好，世界');
    expect(state.messages.single.streaming, isTrue);
    expect(state.lastSeq, 3);
    expect(state.status, 'running');
  });

  test('action and observation update one tool step', () {
    final state = ChatViewState();

    ChatReducer.applyFrame(
      state,
      frame('action', {
        'tool_name': 'web_search',
        'tool_call_id': 'call-1',
        'summary': '搜索 Flutter',
        'security_risk': 'low',
      }),
    );
    expect(state.messages, hasLength(1));
    final stepBefore = state.messages.single.toolSteps.single;
    expect(stepBefore.status, ToolStatus.running);
    expect(state.pendingTool, 'web_search');

    ChatReducer.applyFrame(
      state,
      frame('observation', {
        'tool_name': 'web_search',
        'tool_call_id': 'call-1',
        'content': '结果',
      }),
    );

    final group = state.messages.single;
    expect(group.toolSteps, hasLength(1));
    expect(group.toolSteps.single.status, ToolStatus.done);
    expect(group.toolSteps.single.detail, '结果');
    expect(group.content, contains('已完成 1/1 步'));
  });

  test('approval raises confirmation state and resolves back to running', () {
    final state = ChatViewState();

    ChatReducer.applyFrame(
      state,
      frame('approval_required', {
        'actions': [
          {
            'id': 'a1',
            'tool_name': 'bash',
            'summary': '执行命令',
            'security_risk': 'high',
          },
        ],
      }),
    );

    expect(state.status, 'waiting_confirmation');
    expect(state.approvals, hasLength(1));
    expect(state.approvals.single.toolName, 'bash');

    ChatReducer.applyFrame(
      state,
      frame('approval_resolved', {'decision': 'approve'}),
    );

    expect(state.approvals, isEmpty);
    expect(state.status, 'running');
  });

  test('idle closes the turn but keeps the tool timeline', () {
    final state = ChatViewState();

    ChatReducer.applyFrame(
      state,
      frame('token', {'kind': 'content', 'text': '完成'}, seq: 1),
    );
    ChatReducer.applyFrame(state, frame('action', {
      'tool_name': 'report',
      'tool_call_id': 'call-9',
    }));
    ChatReducer.applyFrame(
      state,
      frame('status', {'status': 'idle'}, seq: 2),
    );

    expect(state.status, 'idle');
    expect(state.messages, hasLength(2));
    expect(state.messages.first.content, '完成');
    expect(state.messages.first.role, MessageRole.assistant);
    expect(state.messages.last.role, MessageRole.tool);
    expect(state.pendingTool, isEmpty);
  });

  test('idle closes the tool group and stops running steps', () {
    final state = ChatViewState();

    ChatReducer.applyFrame(state, frame('action', {
      'tool_name': 'web_search',
      'tool_call_id': 'call-1',
    }));
    ChatReducer.applyFrame(
      state,
      frame('status', {'status': 'idle'}, seq: 2),
    );

    final group = state.messages.single;
    expect(group.role, MessageRole.tool);
    expect(group.toolClosed, isTrue);
    expect(group.toolSteps.single.status, ToolStatus.stopped);
  });

  test('idle keeps reasoning on historical answers', () {
    final state = ChatViewState();

    ChatReducer.applyFrame(
      state,
      frame('token', {'kind': 'reasoning', 'text': '先想一下'}, seq: 1),
    );
    ChatReducer.applyFrame(
      state,
      frame('token', {'kind': 'content', 'text': '答案'}, seq: 2),
    );
    ChatReducer.applyFrame(
      state,
      frame('message', {
        'source': 'agent',
        'content': '答案',
        'reasoning_content': '先想一下',
      }, seq: 3),
    );
    ChatReducer.applyFrame(
      state,
      frame('status', {'status': 'idle'}, seq: 4),
    );

    final answer = state.messages.single;
    expect(answer.role, MessageRole.assistant);
    expect(answer.reasoning, '先想一下');
  });

  test('a closed tool group does not receive later steps', () {
    final state = ChatViewState();

    ChatReducer.applyFrame(state, frame('action', {
      'tool_name': 'web_search',
      'tool_call_id': 'call-1',
    }));
    ChatReducer.applyFrame(
      state,
      frame('status', {'status': 'idle'}, seq: 2),
    );
    ChatReducer.applyFrame(state, frame('action', {
      'tool_name': 'fetch_url',
      'tool_call_id': 'call-2',
    }, seq: 3));

    final groups = state.messages
        .where((message) => message.role == MessageRole.tool)
        .toList();
    expect(groups, hasLength(2));
    expect(groups.first.toolClosed, isTrue);
    expect(groups.last.toolClosed, isFalse);
    expect(groups.last.toolSteps.single.status, ToolStatus.running);
  });

  test('idle keeps a reasoning-only message that led into tools', () {
    final state = ChatViewState();

    ChatReducer.applyFrame(
      state,
      frame('token', {'kind': 'reasoning', 'text': '先查一下'}, seq: 1),
    );
    ChatReducer.applyFrame(state, frame('action', {
      'tool_name': 'web_search',
      'tool_call_id': 'call-1',
    }, seq: 2));
    ChatReducer.applyFrame(
      state,
      frame('status', {'status': 'idle'}, seq: 3),
    );

    final reasonings = state.messages
        .where((message) => message.role == MessageRole.assistant)
        .toList();
    expect(reasonings, hasLength(1));
    expect(reasonings.single.reasoning, '先查一下');
  });

  test('idle still drops an empty assistant draft', () {
    final state = ChatViewState();
    ChatReducer.applyFrame(
      state,
      frame('token', {'kind': 'content', 'text': ''}, seq: 1),
    );
    ChatReducer.applyFrame(
      state,
      frame('status', {'status': 'idle'}, seq: 2),
    );
    expect(state.messages, isEmpty);
  });

  test('paused and error also close the tool group', () {
    for (final status in ['paused', 'error']) {
      final state = ChatViewState();
      ChatReducer.applyFrame(state, frame('action', {
        'tool_name': 'terminal',
        'tool_call_id': 'call-$status',
      }));
      ChatReducer.applyFrame(state, frame('status', {'status': status}));
      final group = state.messages.single;
      expect(group.toolClosed, isTrue, reason: status);
      expect(group.toolSteps.single.status, ToolStatus.stopped, reason: status);
    }
  });
}
