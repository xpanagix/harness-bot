@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"
title Star Bot Backend

if not exist ".venv\Scripts\python.exe" (
    echo [1/2] 正在安装依赖...
    where uv >nul 2>nul
    if errorlevel 1 (
        echo 未找到 uv，请先安装：https://docs.astral.sh/uv/
        pause
        exit /b 1
    )
    uv sync --python 3.12
)

echo [2/2] 启动 Star Bot 后端：http://127.0.0.1:8000/docs
echo 按 Ctrl+C 停止服务。
".venv\Scripts\python.exe" run.py
if errorlevel 1 pause
