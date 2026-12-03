import io
import json
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from PIL import Image

from app import MAX_UPLOAD_BYTES, SupabasePhotos, create_app

USER_ID = "8aa5f233-931c-4700-971d-e4c63994da49"
OTHER_USER_ID = "73d1be83-d7ba-4264-8a87-1cf066dc0149"
USERS = {"session-a": USER_ID, "session-b": OTHER_USER_ID}


class FakeSupabase(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def reply(self, status, data):
        body = json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def user(self):
        scheme, _, token = self.headers.get("Authorization", "").partition(" ")
        if scheme == "Bearer" and self.headers.get("apikey") == "demo-key":
            return USERS.get(token)
        return None

    def do_GET(self):
        user = self.user()
        if self.path == "/auth/v1/user" and user:
            self.reply(200, {"id": user})
        else:
            self.reply(401, {"error": "unauthorized"})

    def do_POST(self):
        user = self.user()
        content = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        expected = f"/storage/v1/object/menu-photos/{user}/"
        if (
            not user
            or not self.path.startswith(expected)
            or self.headers.get("Content-Type") != "image/webp"
            or self.headers.get("x-upsert") != "false"
        ):
            self.reply(403, {"error": "forbidden"})
        elif self.path in self.server.photos:
            self.reply(400, {"error": "Duplicate", "message": "The resource already exists"})
        else:
            self.server.photos[self.path] = content
            self.reply(200, {"Key": self.path})


class PhotoServiceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.upstream = ThreadingHTTPServer(("127.0.0.1", 0), FakeSupabase)
        cls.thread = threading.Thread(target=cls.upstream.serve_forever, daemon=True)
        cls.thread.start()
        cls.base_url = f"http://127.0.0.1:{cls.upstream.server_port}"
        cls.service = create_app(SupabasePhotos(cls.base_url, "demo-key"))
        with Image.effect_noise((1600, 1000), 40) as image:
            raw = io.BytesIO()
            image.save(raw, format="PNG")
            cls.original = raw.getvalue()

    @classmethod
    def tearDownClass(cls):
        cls.upstream.shutdown()
        cls.thread.join(timeout=5)
        cls.upstream.server_close()

    def setUp(self):
        self.upstream.photos = {}
        self.client = self.service.test_client()

    def upload(self, token="session-a", data=None):
        return self.client.post(
            "/v1/photos",
            content_type="image/png",
            data=self.original if data is None else data,
            headers={"Authorization": f"Bearer {token}", "Origin": "http://localhost:8080"},
        )

    def test_upload_redimensiona_comprime_e_publica(self):
        response = self.upload()
        self.assertEqual(response.status_code, 201, response.json)
        photo = response.json
        self.assertEqual((photo["width"], photo["height"]), (1200, 750))
        self.assertEqual(photo["input_bytes"], len(self.original))
        self.assertLess(photo["output_bytes"], photo["input_bytes"])
        path, content = next(iter(self.upstream.photos.items()))
        self.assertTrue(path.startswith(f"/storage/v1/object/menu-photos/{USER_ID}/"))
        self.assertEqual(photo["url"], self.base_url + path.replace("/object/", "/object/public/"))
        self.assertEqual(len(content), photo["output_bytes"])
        with Image.open(io.BytesIO(content)) as image:
            self.assertEqual(image.format, "WEBP")
            self.assertEqual(image.size, (1200, 750))
        print(f"\nFoto da demonstração: {photo['input_bytes']} -> {photo['output_bytes']} bytes")

    def test_retry_reutiliza_objeto_e_contas_usam_pastas_distintas(self):
        first = self.upload()
        retry = self.upload()
        other = self.upload(token="session-b")
        self.assertEqual([r.status_code for r in (first, retry, other)], [201, 201, 201])
        self.assertEqual(first.json["url"], retry.json["url"])
        self.assertIn(f"/{OTHER_USER_ID}/", other.json["url"])
        self.assertEqual(len(self.upstream.photos), 2)

    def test_rejeita_sessao_invalida_e_arquivo_invalido(self):
        self.assertEqual(self.upload(token="expired").status_code, 401)
        self.assertEqual(self.upload(data=b"not an image").status_code, 422)
        self.assertEqual(self.upload(data=b"0" * (MAX_UPLOAD_BYTES + 1)).status_code, 413)
        self.assertEqual(self.upstream.photos, {})

    def test_health_and_cors(self):
        self.assertEqual(self.client.get("/health").json, {"status": "ok"})
        allowed = self.client.options("/v1/photos", headers={"Origin": "http://localhost:8080"})
        blocked = self.client.options("/v1/photos", headers={"Origin": "https://example.com"})
        self.assertEqual(allowed.headers["Access-Control-Allow-Origin"], "http://localhost:8080")
        self.assertNotIn("Access-Control-Allow-Origin", blocked.headers)
