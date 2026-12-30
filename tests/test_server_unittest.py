"""
server.py 的单元测试 - 使用 Python 内置 unittest + 手工 monkeypatch
不依赖第三方包
"""
import io
import json
import os
import socket
import sys
import tempfile
import unittest
from unittest.mock import MagicMock, patch

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, PROJECT_ROOT)

import server


class TestWebSyncData(unittest.TestCase):
    """测试 web_sync_data 的读写"""

    def test_save_web_sync_data_success(self):
        """保存 web sync 数据成功"""
        with tempfile.TemporaryDirectory() as tmp:
            data_file = os.path.join(tmp, "web_sync_data.json")
            original = server.WEB_SYNC_DATA_FILE
            server.WEB_SYNC_DATA_FILE = data_file
            try:
                data = {"diaries": [{"id": 1, "title": "测试日记"}]}
                server.save_web_sync_data(data)

                with open(data_file, 'r', encoding='utf-8') as f:
                    result = json.load(f)

                self.assertEqual(result, data)
            finally:
                server.WEB_SYNC_DATA_FILE = original

    def test_get_web_sync_data_file_exists(self):
        """web_sync_data.json 存在时正常读取"""
        with tempfile.TemporaryDirectory() as tmp:
            data_file = os.path.join(tmp, "web_sync_data.json")
            original = server.WEB_SYNC_DATA_FILE
            server.WEB_SYNC_DATA_FILE = data_file
            try:
                expected = {"diaries": [{"id": 1, "title": "日记1"}]}
                with open(data_file, 'w', encoding='utf-8') as f:
                    json.dump(expected, f)

                result = server.get_web_sync_data()
                self.assertEqual(result, expected)
            finally:
                server.WEB_SYNC_DATA_FILE = original

    def test_get_web_sync_data_file_missing(self):
        """web_sync_data.json 不存在时返回默认空列表"""
        with tempfile.TemporaryDirectory() as tmp:
            data_file = os.path.join(tmp, "non_existent.json")
            original = server.WEB_SYNC_DATA_FILE
            server.WEB_SYNC_DATA_FILE = data_file
            try:
                result = server.get_web_sync_data()
                self.assertEqual(result, {'diaries': []})
            finally:
                server.WEB_SYNC_DATA_FILE = original

    def test_get_web_sync_data_corrupted(self):
        """web_sync_data.json 损坏时返回默认空列表（吞异常）"""
        with tempfile.TemporaryDirectory() as tmp:
            data_file = os.path.join(tmp, "corrupted.json")
            with open(data_file, 'w', encoding='utf-8') as f:
                f.write("not valid json{{{")

            original = server.WEB_SYNC_DATA_FILE
            server.WEB_SYNC_DATA_FILE = data_file
            try:
                result = server.get_web_sync_data()
                self.assertEqual(result, {'diaries': []})
            finally:
                server.WEB_SYNC_DATA_FILE = original


class TestPortFinding(unittest.TestCase):
    """测试 find_free_port（monkeypatch socket.socket）"""

    def test_find_free_port_second_try(self):
        """第一个端口被占用，第二个成功"""
        bind_calls = []

        class FakeSocket:
            def __init__(self, *args, **kwargs):
                pass

            def bind(self, addr):
                bind_calls.append(addr)
                if len(bind_calls) == 1:
                    raise OSError("Address already in use")

            def __enter__(self):
                return self

            def __exit__(self, *args):
                pass

        original_socket = socket.socket
        socket.socket = FakeSocket
        try:
            result = server.find_free_port(start_port=8080)
            self.assertEqual(result, 8081)
            self.assertEqual(len(bind_calls), 2)
        finally:
            socket.socket = original_socket

    def test_find_free_port_all_used(self):
        """所有端口都被占用，返回 None"""
        class FakeSocket:
            def __init__(self, *args, **kwargs):
                pass

            def bind(self, addr):
                raise OSError("Address already in use")

            def __enter__(self):
                return self

            def __exit__(self, *args):
                pass

        original_socket = socket.socket
        socket.socket = FakeSocket
        try:
            result = server.find_free_port(start_port=8080, max_attempts=5)
            self.assertIsNone(result)
        finally:
            socket.socket = original_socket


class TestRequestHandler(unittest.TestCase):
    """测试 HTTP 请求处理器 - monkeypatch IO"""

    def _make_handler_with_io(self, wfile_callback, response_callback=None,
                               header_callback=None):
        """构造 handler，patch 其 IO 方法"""
        handler = object.__new__(server.JNRequestHandler)
        handler.send_response = lambda c: (
            response_callback(c) if response_callback else None
        )
        handler.send_header = lambda k, v: (
            header_callback(k, v) if header_callback else None
        )
        handler.end_headers = lambda: None
        fake_wfile = MagicMock()
        fake_wfile.write = lambda d: wfile_callback(d)
        handler.wfile = fake_wfile
        return handler

    def test_handle_status_returns_ok(self):
        """测试 /api/sync/status 返回 status=ok"""
        response_code = []
        written = []
        handler = self._make_handler_with_io(
            wfile_callback=lambda d: written.append(d),
            response_callback=lambda c: response_code.append(c),
        )

        handler._handle_status()

        self.assertEqual(response_code, [200])
        body = json.loads(written[0])
        self.assertEqual(body['status'], 'ok')
        self.assertEqual(body['device'], 'JingerNote PC Server')

    def test_handle_push_data_writes_file(self):
        """测试 /api/sync/push 接收手机数据并写入文件"""
        with tempfile.TemporaryDirectory() as tmp:
            tmp_file = os.path.join(tmp, "sync_data.json")
            original = server.SYNC_DATA_FILE
            server.SYNC_DATA_FILE = tmp_file
            try:
                written = []
                handler = self._make_handler_with_io(
                    wfile_callback=lambda d: written.append(d),
                )

                test_data = {"diaries": [{"id": 1, "title": "日记1"}]}
                body = json.dumps(test_data).encode('utf-8')
                handler.headers = {'Content-Length': str(len(body))}
                handler.rfile = io.BytesIO(body)

                with patch('builtins.print'):
                    handler._handle_push_data()

                with open(tmp_file, 'r', encoding='utf-8') as f:
                    saved = json.load(f)
                self.assertEqual(saved, test_data)

                response = json.loads(written[0])
                self.assertTrue(response['success'])
                self.assertEqual(response['count'], 1)
            finally:
                server.SYNC_DATA_FILE = original

    def test_handle_push_data_invalid_json_returns_500(self):
        """推送损坏 JSON 返回 500 错误"""
        with tempfile.TemporaryDirectory() as tmp:
            tmp_file = os.path.join(tmp, "sync_data.json")
            original = server.SYNC_DATA_FILE
            server.SYNC_DATA_FILE = tmp_file
            try:
                written = []
                response_code = []
                handler = self._make_handler_with_io(
                    wfile_callback=lambda d: written.append(d),
                    response_callback=lambda c: response_code.append(c),
                )

                handler.headers = {'Content-Length': '20'}
                handler.rfile = io.BytesIO(b"not valid json{{{")

                with patch('builtins.print'):
                    handler._handle_push_data()

                self.assertEqual(response_code, [500])
                response = json.loads(written[0])
                self.assertFalse(response['success'])
                self.assertIn('error', response)
            finally:
                server.SYNC_DATA_FILE = original

    def test_handle_get_web_data_default_empty(self):
        """测试 /api/sync/web-data - 没有数据时返回空列表"""
        with tempfile.TemporaryDirectory() as tmp:
            tmp_file = os.path.join(tmp, "web_sync_data.json")
            original = server.WEB_SYNC_DATA_FILE
            server.WEB_SYNC_DATA_FILE = tmp_file
            try:
                written = []
                handler = self._make_handler_with_io(
                    wfile_callback=lambda d: written.append(d),
                )

                handler._handle_get_web_data()

                response = json.loads(written[0])
                self.assertEqual(response, {'diaries': []})
            finally:
                server.WEB_SYNC_DATA_FILE = original

    def test_handle_save_web_data(self):
        """测试保存 web 端同步数据到文件"""
        with tempfile.TemporaryDirectory() as tmp:
            tmp_file = os.path.join(tmp, "web_sync_data.json")
            original = server.WEB_SYNC_DATA_FILE
            server.WEB_SYNC_DATA_FILE = tmp_file
            try:
                written = []
                handler = self._make_handler_with_io(
                    wfile_callback=lambda d: written.append(d),
                )

                test_data = {"diaries": [{"id": 42, "title": "Web日记"}]}
                body = json.dumps(test_data).encode('utf-8')
                handler.headers = {'Content-Length': str(len(body))}
                handler.rfile = io.BytesIO(body)

                with patch('builtins.print'):
                    handler._handle_save_web_data()

                with open(tmp_file, 'r', encoding='utf-8') as f:
                    saved = json.load(f)
                self.assertEqual(saved, test_data)

                response = json.loads(written[0])
                self.assertTrue(response['success'])
                self.assertEqual(response['count'], 1)
            finally:
                server.WEB_SYNC_DATA_FILE = original

    def test_handle_sync_page_contains_ip_and_port(self):
        """测试 /sync 页面返回 HTML 并包含正确的 IP/端口"""
        written = []
        response_code = []
        handler = self._make_handler_with_io(
            wfile_callback=lambda d: written.append(d),
            response_callback=lambda c: response_code.append(c),
        )

        original_gethostbyname = socket.gethostbyname
        original_gethostname = socket.gethostname

        socket.gethostname = lambda: 'testhost'
        socket.gethostbyname = lambda h: '192.168.1.100'

        class FakeServer:
            server_address = ("", 8080)

        handler.server = FakeServer()

        try:
            handler._handle_sync_page()

            self.assertEqual(response_code, [200])
            html = written[0].decode('utf-8')
            self.assertIn('JingerNote', html)
            self.assertIn('192.168.1.100:8080', html)
            self.assertIn('/api/sync/qrcode', html)
        finally:
            socket.gethostbyname = original_gethostbyname
            socket.gethostname = original_gethostname

    def test_handle_qrcode_missing_url_param_redirects(self):
        """测试二维码 API 缺少 url 参数时返回 302 重定向"""
        response_code = []
        location = []

        def header_cb(k, v):
            if k == 'Location':
                location.append(v)

        handler = self._make_handler_with_io(
            wfile_callback=lambda d: None,
            response_callback=lambda c: response_code.append(c),
            header_callback=header_cb,
        )
        handler.path = '/api/sync/qrcode'  # 没有 ?url= 参数
        handler._handle_qrcode()

        self.assertEqual(response_code, [302])
        self.assertEqual(len(location), 1)
        self.assertIn('api.qrserver.com', location[0])


class TestLogSilence(unittest.TestCase):
    """测试 log_message 在异常时静默不崩溃"""

    def test_log_message_does_not_raise_on_encoding_error(self):
        """log_message 内部异常不传递到调用方"""
        handler = object.__new__(server.JNRequestHandler)

        fake_stdout = MagicMock()
        fake_stdout.buffer.write = lambda d: (_ for _ in ()).throw(
            UnicodeError("Encoding issue")
        )

        original_stdout = sys.stdout
        sys.stdout = fake_stdout
        try:
            handler.log_message("%s %s", "GET", "/test")
            # 没抛异常 = 测试通过
        finally:
            sys.stdout = original_stdout


if __name__ == '__main__':
    unittest.main(verbosity=2)
