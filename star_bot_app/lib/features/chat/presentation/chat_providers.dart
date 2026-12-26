import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/chat_models.dart';
import 'chat_controller.dart';

final chatControllerProvider = NotifierProvider<ChatController, ChatViewState>(
  ChatController.new,
);
