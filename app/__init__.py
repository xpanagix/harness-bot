"""Star Bot - universal research / orchestration / browser agent backend."""

import os


os.environ.setdefault("OPENHANDS_SUPPRESS_BANNER", "1")
# 跳过 LiteLLM 启动时从 GitHub 拉取价格表（离线/代理环境会卡住数秒并打警告）。
os.environ.setdefault("LITELLM_LOCAL_MODEL_COST_MAP", "True")

__version__ = "0.1.0"
