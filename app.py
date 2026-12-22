"""Local video/audio downloader: FastAPI + yt-dlp + ffmpeg."""
import shutil
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Literal
from urllib.parse import urlsplit

from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel
from starlette.middleware.trustedhost import TrustedHostMiddleware
from yt_dlp import YoutubeDL
from yt_dlp.utils import DownloadError

ROOT = Path(__file__).parent
DOWNLOADS = ROOT / "downloads"
KEEP_SECONDS = 3600
ALLOWED_HOSTS = {"youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"}
BASE_OPTS = {
    "quiet": True,
    "no_warnings": True,
    "noprogress": True,
    "noplaylist": True,
    "js_runtimes": {"node": {}},
}

# Files left by an earlier run have no job pointing at them any more.
shutil.rmtree(DOWNLOADS, ignore_errors=True)
DOWNLOADS.mkdir()

app = FastAPI()
# Rejects other websites that try to reach this local server through DNS rebinding.
app.add_middleware(TrustedHostMiddleware, allowed_hosts=["localhost", "127.0.0.1"])
pool = ThreadPoolExecutor(max_workers=2)
jobs: dict[str, dict] = {}


class InfoRequest(BaseModel):
    url: str


class JobRequest(InfoRequest):
    kind: Literal["mp4", "mp3", "m4a"]
    quality: int = 0  # mp4: resolution, mp3: kbps, m4a: ignored


def check_url(url: str) -> str:
    url = url.strip()
    if "://" not in url:
        url = "https://" + url
    try:
        parts = urlsplit(url)
        valid = parts.scheme in ("http", "https") and parts.hostname in ALLOWED_HOSTS
    except ValueError:
        valid = False
    if not valid:
        raise HTTPException(400, "Please paste a valid YouTube link.")
    return url


def clean_error(error: Exception) -> str:
    return str(error).replace("ERROR: ", "").strip()[:400]


def resolution(fmt: dict) -> int:
    """The short side, so a vertical 1080x1920 video counts as 1080p."""
    return min(fmt.get("width") or 0, fmt.get("height") or 0)


@app.post("/api/info")
def info(req: InfoRequest):
    url = check_url(req.url)
    try:
        with YoutubeDL(BASE_OPTS) as ydl:
            data = ydl.extract_info(url, download=False)
    except DownloadError as e:
        raise HTTPException(422, clean_error(e))
    if data.get("_type") == "playlist":
        raise HTTPException(400, "Playlists and channels are not supported yet. Paste a single video link.")
    if data.get("live_status") in ("is_live", "is_upcoming"):
        raise HTTPException(400, "Live and upcoming streams are not supported yet.")
    videos = [f for f in data.get("formats", []) if f.get("vcodec") not in (None, "none")]
    return {
        "url": data["webpage_url"],
        "title": data.get("title"),
        "channel": data.get("channel") or data.get("uploader"),
        "duration": data.get("duration"),
        "thumbnail": data.get("thumbnail"),
        "resolutions": sorted({resolution(f) for f in videos} - {0}, reverse=True),
    }


def run_job(job_id: str, url: str, kind: str, quality: int):
    job = jobs[job_id]
    folder = DOWNLOADS / job_id
    folder.mkdir()

    def on_progress(d):
        if d["status"] == "downloading":
            total = d.get("total_bytes") or d.get("total_bytes_estimate")
            job.update(
                status="downloading",
                # Video and audio arrive as separate files, so name the current one.
                part="audio" if d["info_dict"].get("vcodec") == "none" else "video",
                percent=round(d["downloaded_bytes"] / total * 100, 1) if total else None,
                speed=d.get("speed"),
            )
        elif d["status"] == "finished":
            job.update(status="processing")

    opts = {
        **BASE_OPTS,
        "outtmpl": str(folder / "%(title).150B.%(ext)s"),
        "progress_hooks": [on_progress],
    }
    if kind == "mp4":
        # At equal resolution prefer H.264 + AAC, which plays everywhere.
        opts |= {
            "format": "bv*+ba/b",
            "format_sort": [f"res:{quality}", "vcodec:h264", "acodec:aac"],
            "merge_output_format": "mp4",
            "postprocessors": [{"key": "FFmpegVideoRemuxer", "preferedformat": "mp4"}],
        }
    else:
        opts |= {
            "format": "ba[ext=m4a]/ba/b" if kind == "m4a" else "ba/b",
            "writethumbnail": True,
            "postprocessors": [
                {
                    "key": "FFmpegExtractAudio",
                    "preferredcodec": kind,
                    "preferredquality": str(quality) if kind == "mp3" else None,
                },
                {"key": "FFmpegMetadata"},
                {"key": "FFmpegThumbnailsConvertor", "format": "jpg"},
                {"key": "EmbedThumbnail"},
            ],
        }
    try:
        with YoutubeDL(opts) as ydl:
            ydl.extract_info(url)
        path = next(folder.glob(f"*.{kind}"))
        job.update(status="done", path=path, filename=path.name, size=path.stat().st_size)
    except Exception as e:
        job.update(status="error", error=clean_error(e) or "Could not create the file.")
        shutil.rmtree(folder, ignore_errors=True)
    job["finished"] = time.time()


@app.post("/api/jobs")
def create_job(req: JobRequest):
    url = check_url(req.url)
    if req.kind == "mp4" and not 100 <= req.quality <= 4320:
        raise HTTPException(400, "Invalid resolution.")
    if req.kind == "mp3" and req.quality not in (128, 192, 320):
        raise HTTPException(400, "Invalid MP3 quality.")
    job_id = uuid.uuid4().hex
    jobs[job_id] = {"status": "queued"}
    pool.submit(run_job, job_id, url, req.kind, req.quality)
    return {"id": job_id}


def get_job(job_id: str) -> dict:
    if job_id not in jobs:
        raise HTTPException(404, "This download has expired.")
    return jobs[job_id]


@app.get("/api/jobs/{job_id}")
def job_status(job_id: str):
    return {k: v for k, v in get_job(job_id).items() if k != "path"}


@app.get("/api/jobs/{job_id}/file")
def job_file(job_id: str):
    job = get_job(job_id)
    if job["status"] != "done":
        raise HTTPException(409, "The file is not ready yet.")
    return FileResponse(job["path"], filename=job["filename"])


def cleanup_loop():
    while True:
        time.sleep(60)
        for job_id, job in list(jobs.items()):
            if time.time() - job.get("finished", time.time()) > KEEP_SECONDS:
                shutil.rmtree(DOWNLOADS / job_id, ignore_errors=True)
                jobs.pop(job_id, None)


threading.Thread(target=cleanup_loop, daemon=True).start()
app.mount("/", StaticFiles(directory=ROOT / "static", html=True))
