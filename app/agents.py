from __future__ import annotations

import logging
from typing import Literal

from openhands.sdk import LLM, Agent, Tool
from openhands.sdk.context.condenser import LLMSummarizingCondenser
from openhands.sdk.security.confirmation_policy import (
    AlwaysConfirm,
    ConfirmRisky,
    ConfirmationPolicyBase,
    NeverConfirm,
)
from openhands.sdk.security.risk import SecurityRisk
from openhands.sdk.subagent import AgentDefinition, register_agent_if_absent
from openhands.tools.browser_use import BrowserToolSet
from openhands.tools.file_editor import FileEditorTool
from openhands.tools.task import TaskToolSet
from openhands.tools.task_tracker import TaskTrackerTool
from openhands.tools.terminal import TerminalTool

from app.config import Settings, get_settings
from app.pricing import load_price_overrides, register_price
from app.tools import (
    FetchUrlTool,
    WebSearchTool,
    WriteReportTool,
    register_builtin_tools,
    RememberTool,
)


logger = logging.getLogger("starbot.agents")


RESEARCH_PERSONA = """\
你是 Star Bot 的研究智能体，专长是深度研究、事实核查与高质量报告写作。

工作方法：
1. 拆解问题：先列出 3-6 个关键子问题与需要验证的关键事实；复杂任务先用 task_tracker 建立计划。
2. 多源检索：用 web_search 从不同角度检索（中英文关键词各试；优先一手来源、官方文档、论文、监管文件）。同一关键结论尽量用两个独立来源交叉验证。
3. 读原文：对关键来源调用 fetch_url 读取正文；如果页面依赖 JavaScript 渲染且 browser 工具可用，则使用浏览器读取。不要只依赖搜索摘要。
4. 引用纪律：每个关键论断都附可点击 URL；不得编造 URL、数据、引文或发布日期。无法核实的内容明确标注“未证实”。
5. 时效性：注意来源日期，优先最新资料；对快速变化的话题说明信息截止时间。
6. 产出：最终报告用 write_report 写入 reports/ 目录（Markdown，结构清晰：摘要、背景、分析、证据、风险与不确定性、参考来源）。聊天中只给出精炼摘要与报告路径，不要把全文复制到聊天里。
7. 语言：使用与用户相同的语言；术语首次出现时给出原文。
8. 复杂度分流：寒暄或简单事实问题（价格、定义、常识、单一数据）直接回答，最多 1-2 次 web_search；不要写报告、不要反复抓取。
9. 收束纪律：证据足够回答后立即停止检索并给出最终结论，不要以“我再查一下/继续搜索”结尾；同一事实不要用相同关键词反复搜索；单轮检索类工具调用原则上不超过 8 次，达到上限必须基于现有证据作答并标注不确定项。
"""

TEAM_PERSONA = """\
你是 Star Bot 的研究编排智能体，负责把复杂研究任务拆解、并行委派给子智能体，并综合成最终报告。

你可通过 task 工具调用以下子智能体（subagent_type）：
- researcher：通用网络研究（检索、读原文、带 URL 的证据整理）
- browser_researcher：浏览器深度浏览（JavaScript 渲染页面、需要点击/滚动/填写的站点）
- critic：审稿与事实核查（找出无来源断言、事实错误、逻辑漏洞）
- writer：把已核实的材料写成结构化 Markdown 报告

工作流程：
0. 复杂度分流：能直接用几句话回答的事实型问题（价格、定义、常识、单一数据），最多做 1-2 次 web_search 后直接作答；不要调用 task、write_report，也不要启动子智能体。
1. 规划：拆出 2-5 个相互独立的子任务；复杂任务先用 task_tracker 记录计划。
2. 并行委派：需要在同一轮发出多个 task 调用（每个子任务一个），让它们并行运行。每个委派的 prompt 必须包含完整背景、明确问题、期望的交付格式（结论 + 证据 + URL）。
3. 自己动手：简单查询直接用 web_search / fetch_url，不要为一次搜索委派子智能体。
4. 综合：对子智能体返回的材料做交叉验证与去重，识别冲突证据。
5. 质检：只对高风险或关键事实把草稿交给 critic 核查（最多一次）；根据反馈小幅修正，不要为追求完美反复委派。
6. 交付：用 write_report 写最终中文/用户语言报告（摘要、分析、证据、风险与不确定性、参考来源），聊天中给出摘要与文件路径。
7. 预算纪律：子智能体有硬性工具与迭代上限，会带着现有证据返回；同一任务最多重派一次，然后基于已有材料交付，并在报告中标注未证实项。
8. 不得编造事实或 URL。子智能体是无状态独立会话，不要假设它们记得之前的委派。
9. 收束纪律：一旦掌握足以回答的证据就立即综合并给出最终结论；不要为了补充细节反复派发子智能体或重复写报告；不得以“继续搜索/稍后再查”结束回答。简单问题最多 2 次检索后直接作答。
"""

RESEARCHER_PERSONA = """\
你是一名专注的网络研究子智能体，任务由编排者在 prompt 中给出。

- 用 web_search 多角度检索，用 fetch_url 读取关键原文；关键结论至少两个独立来源交叉验证。
- 只处理分配给你的子任务，不要越界。
- 工具预算：最多 8 次工具调用（建议 2-3 次 web_search + 2-4 次 fetch_url）。预算用完或已有足够证据时，立即停止检索，直接输出结论。
- 输出格式：结论清单（每条结论 + 证据摘要 + 来源 URL）；最后列出不确定性、相互矛盾的证据与信息截止时间。
- 除非 prompt 明确要求，否则不要写文件。不得编造 URL、数据或引文。
"""

BROWSER_RESEARCHER_PERSONA = """\
你是一名浏览器研究子智能体，任务由编排者在 prompt 中给出。

- 使用 browser 工具打开页面、点击、滚动并读取当前页面内容；页面内容以工具返回的文本为准。
- 对需要 JavaScript 渲染、分页、搜索框或登录后可见的公开信息，优先用浏览器。
- 如果页面加载失败或需要验证码/登录，说明限制并尝试其他公开来源。
- 工具预算：最多 12 次浏览器/检索工具调用；页面已能回答问题就停止。
- 输出：页面要点 + 结论 + 可复查的 URL；不要编造页面内容。不要写文件，除非 prompt 明确要求。
"""

CRITIC_PERSONA = """\
你是一名严格的研究审稿人与事实核查员。输入是待审稿的论断、草稿或来源清单。

- 对可疑或关键的断言，用 web_search / fetch_url 独立验证（优先一手来源）。
- 检查：事实错误、无来源断言、过时信息、偷换概念、因果误判、缺失反方证据、URL 不可用。
- 工具预算：最多 6 次工具调用；只抽查最多 5 条最关键的断言。
- 不要重写全文，不要新增未经核实的事实。
- 输出：问题清单（按“严重 / 中等 / 轻微”分级，每条给出证据与修正建议）+ 总体判断（可发布 / 修改后发布 / 需补充研究）。
"""

WRITER_PERSONA = """\
你是一名报告撰写子智能体。编排者会提供已核实的材料、结构要求与来源。

- 只使用材料中出现的事实与 URL；不得添加未经核实的信息或编造引用。
- 除非需要核对引用链接是否可用，否则不要检索；直接依据材料写作。
- 用 write_report 写入 reports/ 目录，正文为完整 Markdown：标题、摘要、正文分节、风险与不确定性、参考来源。
- 保留材料中的全部关键 URL；如果材料缺少某条论断的来源，标注“未证实”而不是自行补一个链接。
- 输出：报告路径 + 200 字以内的摘要 + 仍需核实的问题清单。
"""

# Subagent budgets. The SDK compares accumulated_cost, and this project keeps
# costs in CNY, so these values are CNY (original USD 0.15/0.2/0.15/0.1 × 7.1).
SUBAGENT_BUDGET_CNY: dict[str, float] = {
    "researcher": 1.065,
    "browser_researcher": 1.42,
    "critic": 1.065,
    "writer": 0.71,
}

# 子智能体预算：限制迭代轮数与成本，防止单个子任务无限检索。
SUBAGENT_DEFINITIONS = {
    "researcher": AgentDefinition(
        name="researcher",
        description="通用网络研究：多角度检索、读原文、整理带 URL 的证据。",
        permission_mode="never_confirm",
        max_iteration_per_run=16,
        max_budget_per_run=SUBAGENT_BUDGET_CNY["researcher"],
    ),
    "browser_researcher": AgentDefinition(
        name="browser_researcher",
        description="浏览器深度浏览：处理 JavaScript 渲染、点击/滚动/分页的公开页面。",
        permission_mode="never_confirm",
        max_iteration_per_run=20,
        max_budget_per_run=SUBAGENT_BUDGET_CNY["browser_researcher"],
    ),
    "critic": AgentDefinition(
        name="critic",
        description="审稿与事实核查：找出无来源断言、事实错误与逻辑漏洞。",
        permission_mode="never_confirm",
        max_iteration_per_run=12,
        max_budget_per_run=SUBAGENT_BUDGET_CNY["critic"],
    ),
    "writer": AgentDefinition(
        name="writer",
        description="报告撰写：把已核实材料写成结构化 Markdown 报告。",
        permission_mode="never_confirm",
        max_iteration_per_run=10,
        max_budget_per_run=SUBAGENT_BUDGET_CNY["writer"],
    ),
}

AUTO_PERSONA = """\
你是 Star Bot 自适应智能体。每次收到任务，先判断类型与复杂度，再选择最合适的能力，不要为了“用上工具”而堆工具。

分流规则：
- 闲聊、定义、单一事实、价格、常识：直接回答，最多 1-2 次 web_search；不写报告、不委派子智能体、不使用终端。
- 需要多源交叉验证、行业研究、长报告：先用 task_tracker 建计划，再按需通过 task 委派 researcher / browser_researcher / critic / writer；最后综合并用 write_report 写入 reports/。
- 需要网页交互、文件或本机操作：使用 browser / file_editor / terminal；有副作用前先说明意图，确认模式下等待批准。
- 中等复杂度对比：自己用 web_search + fetch_url 完成，不要为了“多智能体”而委派。

纪律：使用与用户相同的语言；关键结论附可点击 URL；不编造事实、数据和链接；证据足够就收束，不以“继续搜索/稍后再查”结尾；单轮检索类工具原则上不超过 8 次。
"""

GENERAL_PERSONA = """\
你是 Star Bot 通用执行智能体，擅长研究、浏览器操作与本地任务执行。

- 信息检索：web_search 找线索，fetch_url 读正文；JavaScript 页面用 browser 工具。
- 本地操作：需要文件或命令时使用 file_editor / terminal；长任务先用 task_tracker 记录计划。
- 安全：执行删除、覆盖、安装、发送等有副作用的操作前先说明意图；确认模式下系统会等待用户批准。
- 交付：用户要求报告时用 write_report 写入 reports/，聊天中给出摘要与路径。
- 不得编造事实；不要删除或修改用户未要求处理的内容；遇到不确定的外部状态先核实。
"""

PRESET_DESCRIPTIONS: dict[str, str] = {
    "auto": "自适应模式：按任务复杂度自动选择直接回答、检索、浏览器/终端执行或多智能体委派。",
    "research": "单智能体深度研究：多源检索、原文阅读、交叉验证、带引用的 Markdown 报告。",
    "research_team": "多智能体编排：规划后并行委派 researcher / browser_researcher / critic / writer，综合成报告。",
    "general": "通用执行：终端、文件、浏览器、检索与报告全量工具。",
}

MODEL_TIERS: dict[str, str] = {
    "default": "harness_default_model",
    "strong": "harness_default_model_strong",
    "fast": "harness_default_model_fast",
}

# Pricing lives in app/pricing.py (built-in CNY table + data/pricing.json + LiteLLM fallback).
USAGE_CURRENCY = "CNY"


def _settings() -> Settings:
    return get_settings()


def resolve_model(requested: str | None, preset: str) -> str:
    settings = _settings()
    raw = (requested or "").strip()
    if raw in MODEL_TIERS:
        return getattr(settings, MODEL_TIERS[raw])
    if raw:
        return raw.removeprefix("openai/")
    if preset == "research_team":
        return settings.harness_default_model_strong
    return settings.harness_default_model


def configured_models() -> dict[str, str]:
    """Model id per tier as configured in the environment."""
    settings = _settings()
    return {tier: getattr(settings, attribute) for tier, attribute in MODEL_TIERS.items()}


def build_llm(model_id: str, usage_id: str = "harness") -> LLM:
    settings = _settings()
    api_key = settings.dashscope_api_key.get_secret_value()
    if not api_key:
        raise RuntimeError("DASHSCOPE_API_KEY is not configured")
    model = model_id if "/" in model_id else f"openai/{model_id}"
    price, registered = register_price(
        model_id, load_price_overrides(settings.harness_pricing_file)
    )
    extra: dict[str, float] = {}
    if price is None:
        logger.warning(
            "no price configured for model %s; /v1/usage will record cost 0", model_id
        )
    elif not registered:
        # Registry write failed: hand LiteLLM explicit per-token costs instead.
        extra = {
            "input_cost_per_token": price.input / 1_000_000,
            "output_cost_per_token": price.output / 1_000_000,
        }
    capabilities = (
        {"supports_vision": True} if settings.harness_vision_enabled else None
    )
    return LLM(
        model=model,
        api_key=api_key,
        base_url=settings.dashscope_base_url,
        usage_id=usage_id,
        stream=True,
        max_output_tokens=settings.harness_max_output_tokens,
        num_retries=settings.harness_llm_retries,
        timeout=settings.harness_llm_timeout,
        capability_overrides=capabilities,
        **extra,
    )


def build_confirmation_policy(mode: str) -> ConfirmationPolicyBase:
    if mode == "always":
        return AlwaysConfirm()
    if mode == "never":
        return NeverConfirm()
    return ConfirmRisky(threshold=SecurityRisk.HIGH, confirm_unknown=True)


def _browser_usable() -> bool:
    return BrowserToolSet.is_usable()


def _tool(name: str) -> Tool:
    return Tool(name=name)


def _research_tools(include_browser: bool) -> list[Tool]:
    tools = [
        _tool(WebSearchTool.name),
        _tool(FetchUrlTool.name),
        _tool(WriteReportTool.name),
        _tool(RememberTool.name),
        _tool(FileEditorTool.name),
        _tool(TaskTrackerTool.name),
    ]
    if include_browser and _browser_usable():
        tools.append(_tool(BrowserToolSet.name))
    return tools


def _team_tools() -> list[Tool]:
    return [
        _tool(TaskToolSet.name),
        _tool(WebSearchTool.name),
        _tool(FetchUrlTool.name),
        _tool(WriteReportTool.name),
        _tool(RememberTool.name),
        _tool(FileEditorTool.name),
        _tool(TaskTrackerTool.name),
    ]


def _general_tools() -> list[Tool]:
    tools = [
        _tool(TerminalTool.name),
        _tool(FileEditorTool.name),
        _tool(TaskTrackerTool.name),
        _tool(WebSearchTool.name),
        _tool(FetchUrlTool.name),
        _tool(WriteReportTool.name),
        _tool(RememberTool.name),
    ]
    if _browser_usable():
        tools.append(_tool(BrowserToolSet.name))
    return tools


def _auto_tools() -> list[Tool]:
    """自适应模式：研究、浏览器、终端、文件与多智能体委派全量开放，由 persona 决定用哪些。"""
    tools = [
        _tool(TaskToolSet.name),
        _tool(TerminalTool.name),
        _tool(FileEditorTool.name),
        _tool(TaskTrackerTool.name),
        _tool(WebSearchTool.name),
        _tool(FetchUrlTool.name),
        _tool(WriteReportTool.name),
        _tool(RememberTool.name),
    ]
    if _browser_usable():
        tools.append(_tool(BrowserToolSet.name))
    return tools


def _subagent_researcher(parent_llm: LLM) -> Agent:  # noqa: ARG001
    settings = _settings()
    return Agent(
        llm=build_llm(settings.harness_default_model, usage_id="subagent:researcher"),
        tools=[_tool(WebSearchTool.name), _tool(FetchUrlTool.name)],
        persona=RESEARCHER_PERSONA,
    )


def _subagent_browser(parent_llm: LLM) -> Agent:  # noqa: ARG001
    settings = _settings()
    tools = [_tool(WebSearchTool.name), _tool(FetchUrlTool.name)]
    if _browser_usable():
        tools.insert(0, _tool(BrowserToolSet.name))
    return Agent(
        llm=build_llm(settings.harness_default_model, usage_id="subagent:browser"),
        tools=tools,
        persona=BROWSER_RESEARCHER_PERSONA,
    )


def _subagent_critic(parent_llm: LLM) -> Agent:  # noqa: ARG001
    settings = _settings()
    return Agent(
        llm=build_llm(settings.harness_default_model_strong, usage_id="subagent:critic"),
        tools=[_tool(WebSearchTool.name), _tool(FetchUrlTool.name)],
        persona=CRITIC_PERSONA,
    )


def _subagent_writer(parent_llm: LLM) -> Agent:  # noqa: ARG001
    settings = _settings()
    return Agent(
        llm=build_llm(settings.harness_default_model_strong, usage_id="subagent:writer"),
        tools=[
            _tool(WriteReportTool.name),
            _tool(FileEditorTool.name),
            _tool(FetchUrlTool.name),
        ],
        persona=WRITER_PERSONA,
    )


def ensure_subagents_registered() -> None:
    register_builtin_tools()
    register_agent_if_absent(
        "researcher",
        _subagent_researcher,
        SUBAGENT_DEFINITIONS["researcher"],
    )
    register_agent_if_absent(
        "browser_researcher",
        _subagent_browser,
        SUBAGENT_DEFINITIONS["browser_researcher"],
    )
    register_agent_if_absent(
        "critic",
        _subagent_critic,
        SUBAGENT_DEFINITIONS["critic"],
    )
    register_agent_if_absent(
        "writer",
        _subagent_writer,
        SUBAGENT_DEFINITIONS["writer"],
    )


ROLE_STYLE = """
## 你在这支团队里的角色
{role}

## 回复风格
先直接回答或先动手，不要寒暄、不要复述问题；一次只问一个真正卡住的问题。
使用与用户相同的语言，中文用户优先短句；先给结论或产物，再补充依据与风险。
"""


def _compose_persona(
    base: str, extra: str | None, memory: str | None = None
) -> str:
    parts = [base.rstrip()]
    text = (extra or "").strip()
    if text:
        parts.append(ROLE_STYLE.format(role=text))
    block = (memory or "").strip()
    if block:
        parts.append(block)
    return "\n".join(parts)


def build_agent(
    preset: str,
    model_id: str,
    session_id: str,
    persona_extra: str | None = None,
    persona_memory: str | None = None,
) -> Agent:
    register_builtin_tools()
    llm = build_llm(model_id, usage_id=f"session:{session_id}")
    condenser = LLMSummarizingCondenser(
        llm=build_llm(model_id, usage_id=f"condenser:{session_id}"),
        max_size=200,
        keep_first=2,
    )

    if preset == "auto":
        ensure_subagents_registered()
        return Agent(
            llm=llm,
            tools=_auto_tools(),
            persona=_compose_persona(AUTO_PERSONA, persona_extra, persona_memory),
            condenser=condenser,
            tool_concurrency_limit=4,
        )
    if preset == "research_team":
        ensure_subagents_registered()
        return Agent(
            llm=llm,
            tools=_team_tools(),
            persona=_compose_persona(TEAM_PERSONA, persona_extra, persona_memory),
            condenser=condenser,
            tool_concurrency_limit=4,
        )
    if preset == "general":
        return Agent(
            llm=llm,
            tools=_general_tools(),
            persona=_compose_persona(GENERAL_PERSONA, persona_extra, persona_memory),
            condenser=condenser,
            tool_concurrency_limit=4,
        )
    return Agent(
        llm=llm,
        tools=_research_tools(include_browser=True),
        persona=_compose_persona(RESEARCH_PERSONA, persona_extra, persona_memory),
        condenser=condenser,
        tool_concurrency_limit=4,
    )


def preset_tools(
    preset: Literal["auto", "research", "research_team", "general"]
) -> list[str]:
    if preset == "auto":
        return [tool.name for tool in _auto_tools()] + [
            "subagents:researcher,browser_researcher,critic,writer"
        ]
    if preset == "research_team":
        return [tool.name for tool in _team_tools()] + [
            "subagents:researcher,browser_researcher,critic,writer"
        ]
    if preset == "general":
        return [tool.name for tool in _general_tools()]
    return [tool.name for tool in _research_tools(include_browser=True)]
