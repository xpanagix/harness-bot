from __future__ import annotations

import asyncio
import base64
import io
import json
import mimetypes
import re
import shutil
import uuid
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from xml.etree import ElementTree

from fastapi import UploadFile


MAX_EXTRACT_CHARS = 2_000_000
UPLOAD_DIR = Path(".starbot") / "uploads"

TEXT_EXTENSIONS = {
    "txt",
    "md",
    "markdown",
    "log",
    "json",
    "jsonl",
    "yaml",
    "yml",
    "toml",
    "ini",
    "conf",
    "csv",
    "tsv",
    "xml",
    "py",
    "js",
    "mjs",
    "cjs",
    "ts",
    "tsx",
    "jsx",
    "css",
    "scss",
    "less",
    "html",
    "htm",
    "sql",
    "sh",
    "bat",
    "ps1",
    "java",
    "go",
    "rs",
    "c",
    "h",
    "cpp",
    "hpp",
    "cs",
    "rb",
    "php",
    "swift",
    "kt",
    "r",
    "m",
    "tex",
}

IMAGE_EXTENSIONS = {"png", "jpg", "jpeg", "webp", "gif", "bmp", "tif", "tiff"}

DOCUMENT_EXTENSIONS = {
    "pdf",
    "docx",
    "doc",
    "xlsx",
    "xls",
    "pptx",
    "ppt",
}

KIND_LABELS = {
    "image": "图片",
    "document": "文档",
    "text": "文本",
    "other": "文件",
}


_MAGIC: dict[str, tuple[tuple[int, bytes], ...]] = {
    "png": ((0, b"\x89PNG\r\n\x1a\n"),),
    "jpg": ((0, b"\xff\xd8\xff"),),
    "jpeg": ((0, b"\xff\xd8\xff"),),
    "gif": ((0, b"GIF87a"), (0, b"GIF89a")),
    "webp": ((0, b"RIFF"), (8, b"WEBP")),
    "bmp": ((0, b"BM"),),
    "tif": ((0, b"II*\x00"), (0, b"MM\x00*")),
    "tiff": ((0, b"II*\x00"), (0, b"MM\x00*")),
    "pdf": ((0, b"%PDF-"),),
    "docx": ((0, b"PK\x03\x04"),),
    "xlsx": ((0, b"PK\x03\x04"),),
    "pptx": ((0, b"PK\x03\x04"),),
    "doc": ((0, b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1"),),
    "xls": ((0, b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1"),),
    "ppt": ((0, b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1"),),
}

ZIP_MAX_ENTRIES = 2048
ZIP_MAX_ENTRY_BYTES = 64 * 1024 * 1024
ZIP_MAX_TOTAL_BYTES = 256 * 1024 * 1024
ZIP_MAX_RATIO = 200


class AttachmentError(ValueError):
    pass


class AttachmentTooLarge(AttachmentError):
    pass


def _check_magic(path: Path, name: str) -> None:
    ext = Path(name).suffix.lstrip(".").lower()
    expected = _MAGIC.get(ext)
    if not expected:
        return
    with path.open("rb") as handle:
        header = handle.read(16)
    if not all(
        header[offset : offset + len(sig)] == sig for offset, sig in expected
    ):
        raise AttachmentError(f"文件内容与扩展名 .{ext} 不符，已拒绝")


def _guard_zip(path: Path) -> None:
    try:
        with zipfile.ZipFile(path) as archive:
            infos = archive.infolist()
    except zipfile.BadZipFile as exc:
        raise AttachmentError("压缩包结构损坏，已拒绝") from exc
    if len(infos) > ZIP_MAX_ENTRIES:
        raise AttachmentError("压缩包条目过多，已拒绝")
    total = 0
    for info in infos:
        if info.file_size > ZIP_MAX_ENTRY_BYTES:
            raise AttachmentError("压缩包内单个文件过大，已拒绝")
        total += info.file_size
        if total > ZIP_MAX_TOTAL_BYTES:
            raise AttachmentError("压缩包解压后体积过大，已拒绝")
        if (
            info.file_size > 1024 * 1024
            and info.compress_size > 0
            and info.file_size / info.compress_size > ZIP_MAX_RATIO
        ):
            raise AttachmentError("压缩包压缩比异常，已拒绝")


def human_size(size: int) -> str:
    if size < 1024:
        return f"{size} B"
    if size < 1024 * 1024:
        return f"{size / 1024:.1f} KB"
    return f"{size / (1024 * 1024):.1f} MB"


def safe_name(raw: str | None) -> str:
    name = Path((raw or "").replace("\\", "/")).name.strip()
    name = re.sub(r'[\x00-\x1f<>:"/\\|?*]', "_", name)
    if name in {"", ".", ".."}:
        name = "file"
    stem = Path(name).stem[:80] or "file"
    suffix = Path(name).suffix[:20]
    return f"{stem}{suffix}"


def classify(name: str, mime: str) -> str:
    ext = Path(name).suffix.lstrip(".").lower()
    if mime.startswith("image/") or ext in IMAGE_EXTENSIONS:
        return "image"
    if ext in DOCUMENT_EXTENSIONS or mime in {
        "application/pdf",
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    }:
        return "document"
    if ext in TEXT_EXTENSIONS or mime.startswith("text/"):
        return "text"
    return "other"


def uploads_root(workspace: Path) -> Path:
    return workspace / UPLOAD_DIR


def upload_dir(workspace: Path, upload_id: str) -> Path:
    if not re.fullmatch(r"[0-9a-f]{32}", upload_id):
        raise AttachmentError("invalid attachment id")
    return uploads_root(workspace) / upload_id


def _relative(workspace: Path, path: Path) -> str:
    return path.relative_to(workspace).as_posix()


def _decode_text(data: bytes) -> str:
    for encoding in ("utf-8-sig", "utf-16", "gb18030"):
        try:
            return data.decode(encoding)
        except UnicodeDecodeError:
            continue
    return data.decode("utf-8", errors="replace")


def _html_text(data: bytes) -> str:
    from bs4 import BeautifulSoup

    soup = BeautifulSoup(data, "html.parser")
    for tag in soup(["script", "style", "noscript"]):
        tag.decompose()
    return soup.get_text("\n")


def _pdf_text(path: Path) -> tuple[str, int, str | None]:
    try:
        from pypdf import PdfReader
    except ImportError:
        return "", 0, "服务器未安装 pypdf，无法读取 PDF"
    try:
        reader = PdfReader(str(path))
        if reader.is_encrypted:
            return "", 0, "PDF 已加密，无法读取"
        pages = len(reader.pages)
        parts: list[str] = []
        for index, page in enumerate(reader.pages[:200]):
            try:
                text = page.extract_text() or ""
            except Exception:
                text = ""
            if text.strip():
                parts.append(f"[第 {index + 1} 页]\n{text}")
        return "\n\n".join(parts), pages, None
    except Exception as exc:  # noqa: BLE001 - surfaced as a friendly note
        return "", 0, f"PDF 解析失败：{exc}"


def _docx_text(path: Path) -> tuple[str, int | None, str | None]:
    try:
        import docx
    except ImportError:
        return "", None, "服务器未安装 python-docx，无法读取 Word"
    try:
        document = docx.Document(str(path))
        parts = [paragraph.text for paragraph in document.paragraphs if paragraph.text.strip()]
        for table in document.tables:
            for row in table.rows:
                cells = [cell.text.strip() for cell in row.cells]
                if any(cells):
                    parts.append("\t".join(cells))
        return "\n".join(parts), None, None
    except Exception as exc:  # noqa: BLE001
        return "", None, f"Word 解析失败：{exc}"


def _xlsx_text(path: Path) -> tuple[str, int | None, str | None]:
    try:
        import openpyxl
    except ImportError:
        return "", None, "服务器未安装 openpyxl，无法读取 Excel；请安装 requirements.txt"
    try:
        workbook = openpyxl.load_workbook(str(path), read_only=True, data_only=True)
        parts: list[str] = []
        for sheet in workbook.worksheets[:20]:
            parts.append(f"[工作表 {sheet.title}]")
            for row_index, row in enumerate(sheet.iter_rows(values_only=True)):
                if row_index >= 1000:
                    parts.append("[…更多行已省略]")
                    break
                cells = [str(cell) for cell in row if cell is not None]
                if cells:
                    parts.append("\t".join(cells))
        workbook.close()
        return "\n".join(parts), len(workbook.sheetnames), None
    except Exception as exc:  # noqa: BLE001
        return "", None, f"Excel 解析失败：{exc}"


def _pptx_text(path: Path) -> tuple[str, int | None, str | None]:
    try:
        with zipfile.ZipFile(path) as archive:
            names = [
                name
                for name in archive.namelist()
                if re.fullmatch(r"ppt/slides/slide\d+\.xml", name)
            ]
            names.sort(key=lambda item: int(re.search(r"(\d+)", item).group(1)))  # type: ignore[union-attr]
            parts: list[str] = []
            for index, name in enumerate(names[:100]):
                root = ElementTree.fromstring(archive.read(name))
                texts = [
                    element.text
                    for element in root.iter()
                    if element.tag.endswith("}t") and element.text
                ]
                if texts:
                    parts.append(f"[第 {index + 1} 页]\n{' '.join(texts)}")
            return "\n\n".join(parts), len(names), None
    except Exception as exc:  # noqa: BLE001
        return "", None, f"PPT 解析失败：{exc}"


def _extract(path: Path, kind: str, name: str) -> tuple[str, int | None, str | None]:
    ext = Path(name).suffix.lstrip(".").lower()
    if ext in {"docx", "xlsx", "pptx"}:
        _guard_zip(path)
    if kind == "text":
        data = path.read_bytes()
        if ext in {"html", "htm"}:
            return _html_text(data), None, None
        return _decode_text(data), None, None
    if ext == "pdf":
        return _pdf_text(path)
    if ext == "docx":
        return _docx_text(path)
    if ext == "doc":
        return "", None, "暂不支持旧版 .doc，请另存为 .docx"
    if ext == "xlsx":
        return _xlsx_text(path)
    if ext == "xls":
        return "", None, "暂不支持旧版 .xls，请另存为 .xlsx"
    if ext == "pptx":
        return _pptx_text(path)
    if ext == "ppt":
        return "", None, "暂不支持旧版 .ppt，请另存为 .pptx"
    return "", None, "暂不支持自动解析此类型文件"


def _truncate_extract(text: str, limit: int) -> str:
    limit = max(2000, min(limit, MAX_EXTRACT_CHARS))
    if len(text) <= limit:
        return text
    return text[:limit] + f"\n\n[…提取内容超过 {limit} 字，已截断]"


def _public_meta(meta: dict[str, Any]) -> dict[str, Any]:
    keys = (
        "id",
        "name",
        "size",
        "mime",
        "kind",
        "path",
        "extracted_chars",
        "pages",
        "width",
        "height",
        "error",
        "created_at",
    )
    return {key: meta.get(key) for key in keys}


async def save_upload(
    workspace: Path,
    upload: UploadFile,
    *,
    max_bytes: int,
    max_text_chars: int,
    display_name: str | None = None,
) -> dict[str, Any]:
    upload_id = uuid.uuid4().hex
    name = safe_name(display_name or upload.filename)
    directory = uploads_root(workspace) / upload_id
    directory.mkdir(parents=True, exist_ok=False)
    destination = directory / name
    size = 0
    try:
        with destination.open("wb") as handle:
            while True:
                chunk = await upload.read(1024 * 1024)
                if not chunk:
                    break
                size += len(chunk)
                if size > max_bytes:
                    raise AttachmentTooLarge(
                        f"文件超过 {human_size(max_bytes)} 上限"
                    )
                handle.write(chunk)
        if size == 0:
            raise AttachmentError("文件为空")
        _check_magic(destination, name)

        mime = (upload.content_type or "").strip()
        if not mime or mime == "application/octet-stream":
            mime = mimetypes.guess_type(name)[0] or "application/octet-stream"
        kind = classify(name, mime)

        width: int | None = None
        height: int | None = None
        error: str | None = None
        if kind == "image":
            try:
                from PIL import Image

                with Image.open(destination) as image:
                    width, height = image.size
            except Exception as exc:  # noqa: BLE001
                kind = "other"
                error = f"图片无法解析：{exc}"

        extracted_chars = 0
        pages: int | None = None
        if kind in {"text", "document"}:
            text, pages, extract_error = await asyncio.to_thread(
                _extract, destination, kind, name
            )
            if extract_error:
                error = extract_error
            if text.strip():
                text = _truncate_extract(text, max_text_chars)
                extracted_chars = len(text)
                (directory / "extracted.txt").write_text(text, encoding="utf-8")

        now = datetime.now(timezone.utc).isoformat(timespec="seconds")
        meta: dict[str, Any] = {
            "id": upload_id,
            "name": name,
            "size": size,
            "mime": mime,
            "kind": kind,
            "path": _relative(workspace, destination),
            "extracted_path": (
                _relative(workspace, directory / "extracted.txt")
                if extracted_chars
                else None
            ),
            "extracted_chars": extracted_chars,
            "pages": pages,
            "width": width,
            "height": height,
            "error": error,
            "created_at": now,
        }
        (directory / "meta.json").write_text(
            json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        return _public_meta(meta)
    except Exception:
        shutil.rmtree(directory, ignore_errors=True)
        raise


def load_upload(workspace: Path, upload_id: str) -> dict[str, Any]:
    directory = upload_dir(workspace, upload_id)
    meta_path = directory / "meta.json"
    if not meta_path.is_file():
        raise AttachmentError("attachment not found")
    try:
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise AttachmentError("attachment metadata is unreadable") from exc
    if not isinstance(meta, dict):
        raise AttachmentError("attachment metadata is unreadable")
    return meta


def upload_path(workspace: Path, upload_id: str, meta: dict[str, Any]) -> Path:
    path = (workspace / str(meta.get("path") or "")).resolve()
    root = uploads_root(workspace).resolve()
    if not path.is_relative_to(root) or not path.is_file():
        raise AttachmentError("attachment file is missing")
    return path


def _image_data_url(path: Path, max_side: int = 1600) -> str:
    try:
        from PIL import Image, ImageOps

        with Image.open(path) as source:
            image = ImageOps.exif_transpose(source)
            if getattr(image, "is_animated", False):
                image.seek(0)
            image.thumbnail((max_side, max_side), Image.LANCZOS)
            has_alpha = image.mode in {"RGBA", "LA"} or (
                image.mode == "P" and "transparency" in image.info
            )
            buffer = io.BytesIO()
            if has_alpha:
                image.convert("RGBA").save(buffer, format="PNG", optimize=True)
                mime = "image/png"
            else:
                image.convert("RGB").save(
                    buffer, format="JPEG", quality=85, optimize=True
                )
                mime = "image/jpeg"
            payload = buffer.getvalue()
            if len(payload) > 8 * 1024 * 1024:
                return ""
            return f"data:{mime};base64,{base64.b64encode(payload).decode()}"
    except Exception:  # noqa: BLE001 - fall back to the raw bytes
        try:
            payload = path.read_bytes()
        except OSError:
            return ""
        if len(payload) > 8 * 1024 * 1024:
            return ""
        mime = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        if not mime.startswith("image/"):
            return ""
        return f"data:{mime};base64,{base64.b64encode(payload).decode()}"


def build_attachment_context(
    content: str,
    metas: list[dict[str, Any]],
    workspace: Path,
    *,
    per_file_chars: int,
    total_chars: int,
) -> tuple[str, list[str]]:
    if not metas:
        return content, []

    question = content.strip() or "请阅读并分析这些附件，先给出结论，再说明关键依据。"
    lines: list[str] = []
    image_urls: list[str] = []
    remaining = max(2000, total_chars)

    for index, meta in enumerate(metas, start=1):
        kind = str(meta.get("kind") or "other")
        name = str(meta.get("name") or "file")
        label = KIND_LABELS.get(kind, "文件")
        size = human_size(int(meta.get("size") or 0))
        path = str(meta.get("path") or "")
        header = f"{index}. {name}（{label}，{size}）"
        details: list[str] = []

        if kind == "image":
            source = workspace / path
            data_url = _image_data_url(source) if source.is_file() else ""
            if data_url:
                image_urls.append(data_url)
                details.append("图片内容已随本条消息附上，可直接查看。")
            else:
                details.append("图片读取失败，无法直接查看。")
            details.append(f"原始文件路径：{path}")
            if meta.get("width") and meta.get("height"):
                details.append(f"尺寸：{meta['width']}×{meta['height']}")
        else:
            extracted_path = meta.get("extracted_path")
            error = meta.get("error")
            details.append(f"原始文件路径：{path}")
            if extracted_path:
                text_path = workspace / str(extracted_path)
                try:
                    text = text_path.read_text(encoding="utf-8", errors="replace")
                except OSError:
                    text = ""
                excerpt = text[: min(per_file_chars, remaining)]
                remaining -= len(excerpt)
                details.append(
                    f"提取文本（{meta.get('extracted_chars') or len(text)} 字"
                    + (f"，本段截取 {len(excerpt)} 字" if len(excerpt) < len(text) else "")
                    + f"；完整文本：{extracted_path}）："
                )
                details.append(f"<附件内容>\n{excerpt}\n</附件内容>")
                if remaining <= 0:
                    details.append("[附件总字数已达上限，其余内容请读取上面的完整文本路径]")
            else:
                details.append("未能自动提取文本。")
            if error:
                details.append(f"解析说明：{error}")
            if meta.get("pages"):
                details.append(f"页数/工作表数：{meta['pages']}")

        lines.append(header)
        lines.extend(f"   {line}" for line in details)

    text = (
        f"{question}\n\n"
        "---\n"
        "用户上传了以下附件，文件已保存在当前会话工作区。"
        "需要完整内容或原始文件时，请使用文件工具读取对应路径。\n"
        + "\n".join(lines)
    )
    return text, image_urls
