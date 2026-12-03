import hashlib
import io
import json
import logging
import os
from urllib.error import HTTPError, URLError
from urllib.request import HTTPRedirectHandler, Request, build_opener
from uuid import UUID

from flask import Flask, jsonify, request
from PIL import Image, ImageOps, UnidentifiedImageError
from waitress import serve
from werkzeug.exceptions import RequestEntityTooLarge

MAX_UPLOAD_BYTES = 12 * 1024 * 1024
MAX_PIXELS = 24_000_000
MAX_DIMENSION = 1200
BUCKET = "menu-photos"
DEFAULT_ORIGINS = "http://localhost:8080,http://127.0.0.1:8080"


class PhotoError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status


class NoRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class SupabasePhotos:
    def __init__(self, url, public_key):
        self.url = url.rstrip("/")
        self.public_key = public_key
        self.opener = build_opener(NoRedirects())

    def _request(self, path, token, *, content=None):
        headers = {"apikey": self.public_key, "Authorization": f"Bearer {token}"}
        if content is not None:
            headers.update({
                "Content-Type": "image/webp",
                "Cache-Control": "max-age=31536000",
                "x-upsert": "false",
            })
        try:
            with self.opener.open(
                Request(self.url + path, data=content, headers=headers),
                timeout=8,
            ) as response:
                return response.read(8192)
        except HTTPError:
            raise
        except (TimeoutError, URLError, OSError) as error:
            raise PhotoError(502, "O Supabase está indisponível. Tente novamente.") from error

    def user_id(self, token):
        try:
            response = self._request("/auth/v1/user", token)
            return str(UUID(json.loads(response)["id"]))
        except HTTPError as error:
            error.close()
            if error.code in (401, 403):
                raise PhotoError(401, "Sua sessão expirou. Entre novamente.") from error
            raise PhotoError(502, "Não foi possível validar a sessão.") from error
        except (TypeError, ValueError, KeyError) as error:
            raise PhotoError(502, "A sessão retornou um usuário inválido.") from error

    def upload(self, user_id, token, content):
        digest = hashlib.sha256(content).hexdigest()
        path = f"{BUCKET}/{user_id}/processed-{digest}.webp"
        try:
            self._request(f"/storage/v1/object/{path}", token, content=content)
        except HTTPError as error:
            with error:
                body = error.read(8192).decode("utf-8", errors="replace").lower()
            duplicate = error.code in (400, 409) and (
                "duplicate" in body.replace(" ", "") or "already exists" in body
            )
            if not duplicate:
                raise PhotoError(502, "Não foi possível salvar a foto no Supabase.") from error
        return f"{self.url}/storage/v1/object/public/{path}"


def optimize_photo(content):
    try:
        with Image.open(io.BytesIO(content), formats=("JPEG", "PNG", "WEBP")) as original:
            if original.width * original.height > MAX_PIXELS:
                raise PhotoError(413, "Escolha uma foto de até 24 megapixels.")
            source_size = original.size
            if getattr(original, "is_animated", False):
                raise PhotoError(422, "Escolha uma foto estática.")
            with ImageOps.exif_transpose(original) as oriented:
                oriented.thumbnail((MAX_DIMENSION, MAX_DIMENSION), Image.Resampling.LANCZOS)
                size = oriented.size
                output = io.BytesIO()
                mode = "RGBA" if oriented.has_transparency_data else "RGB"
                with oriented.convert(mode) as converted:
                    converted.save(output, format="WEBP", quality=80, method=4)
                return output.getvalue(), source_size, size
    except Image.DecompressionBombError as error:
        raise PhotoError(413, "Escolha uma foto de até 24 megapixels.") from error
    except (UnidentifiedImageError, OSError, ValueError, SyntaxError) as error:
        raise PhotoError(422, "Não foi possível ler a foto. Use JPG, PNG ou WebP.") from error


def create_app(storage, origins=DEFAULT_ORIGINS):
    app = Flask(__name__)
    app.config["MAX_CONTENT_LENGTH"] = MAX_UPLOAD_BYTES
    allowed_origins = {origin.strip() for origin in origins.split(",") if origin.strip()}

    @app.after_request
    def allow_browser_access(response):
        origin = request.headers.get("Origin")
        if origin:
            response.vary.add("Origin")
        if origin in allowed_origins:
            response.headers["Access-Control-Allow-Origin"] = origin
            response.headers["Access-Control-Allow-Methods"] = "POST, GET, OPTIONS"
            response.headers["Access-Control-Allow-Headers"] = "Authorization, Content-Type"
        return response

    @app.errorhandler(PhotoError)
    def photo_error(error):
        return jsonify(error=str(error)), error.status

    @app.errorhandler(RequestEntityTooLarge)
    def upload_too_large(_error):
        return jsonify(error="Escolha uma foto de até 12 MB."), 413

    @app.get("/health")
    def health():
        return {"status": "ok"}

    @app.post("/v1/photos")
    def upload_photo():
        scheme, _, token = request.headers.get("Authorization", "").partition(" ")
        if scheme.lower() != "bearer" or not token or any(char.isspace() for char in token):
            raise PhotoError(401, "Entre na sua conta para enviar a foto.")
        if request.mimetype not in ("image/jpeg", "image/png", "image/webp"):
            raise PhotoError(415, "Use JPG, PNG ou WebP.")
        user_id = storage.user_id(token)
        content = request.get_data(cache=False)
        compressed, (source_width, source_height), (width, height) = optimize_photo(content)
        url = storage.upload(user_id, token, compressed)
        app.logger.info(
            "Foto: %sx%s, %s bytes -> %sx%s, %s bytes (WebP)",
            source_width, source_height, len(content), width, height, len(compressed),
        )
        return {
            "url": url,
            "width": width,
            "height": height,
            "input_bytes": len(content),
            "output_bytes": len(compressed),
        }, 201

    return app


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    storage = SupabasePhotos(os.environ["SUPABASE_URL"], os.environ["SUPABASE_ANON_KEY"])
    app = create_app(storage, os.environ.get("PHOTO_ALLOWED_ORIGINS", DEFAULT_ORIGINS))
    serve(
        app,
        host=os.environ.get("PHOTO_HOST", "127.0.0.1"),
        port=int(os.environ.get("PORT", "8081")),
        threads=2,
        max_request_body_size=MAX_UPLOAD_BYTES,
    )
