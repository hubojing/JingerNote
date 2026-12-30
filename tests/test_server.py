"""
server.py 的单元测试 - 使用 pytest monkeypatch
测试文件 IO、socket、http.server 的各种行为
"""
import io
import json
import os
import socket
import sys
import tempfile
import urllib.parse
from unittest.mock import MagicMock, patch

# 确保可以导入 server 模块
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


class TestServerConfig:
    """测试配置文件读取"""

    def test_default_data_dir_when_no_config(self, monkeypatch, tmp_path):
        """当 config.json 不存在时，使用默认数据目录"""
        script_dir = str(tmp_path)
        monkeypatch.setattr(os.path, 'abspath', lambda p: script_dir)
        monkeypatch.setattr(os.path, 'exists', lambda p: False)
        monkeypatch.setattr(os, 'makedirs', lambda *a, **kw: None)

        # 重新加载模块以应用 monkeypatch
        if 'server' in sys.modules:
            del sys.modules['server']

        import server

        assert server.DATA_DIR == r"K:\JingerNote数据"

    def test_config_file_reading(self, monkeypatch, tmp_path):
        """config.json 存在时，使用配置的 data_directory"""
        script_dir = str(tmp_path)
        config_path = os.path.join(script_dir, "config.json")
        custom_dir = os.path.join(script_dir, "custom_data")

        monkeypatch.setattr(os.path, 'abspath', lambda p: script_dir)

        with open(config_path, 'w', encoding='utf-8') as f:
            json.dump({"data_directory": custom_dir}, f, ensure_ascii=False)

        created = []

        def fake_makedirs(path, *args, **kwargs):
            created.append(path)

        monkeypatch.setattr(os, 'makedirs', fake_makedirs)

        if 'server' in sys.modules:
            del sys.modules['server']

        import server

        assert server.DATA_DIR == custom_dir
        assert custom_dir in created

    def test_config_corrupted_uses_default(self, monkeypatch, tmp_path):
        """config.json 损坏时，回退到默认目录"""
        script_dir = str(tmp_path)
        config_path = os.path.join(script_dir, "config.json")

        monkeypatch.setattr(os.path, 'abspath', lambda p: script_dir)
        with open(config_path, 'w', encoding='utf-8') as f:
            f.write("THIS IS NOT JSON{{{")

        monkeypatch.setattr(os, 'makedirs', lambda *a, **kw: None)

        if 'server' in sys.modules:
            del sys.modules['server']

        import server

        assert server.DATA_DIR == r"K:\JingerNote数据"


class TestWebSyncData:
    """测试 web_sync_data 的读写"""

    def test_save_web_sync_data_success(self, tmp_path):
        """保存 web sync 数据成功"""
        # monkeypatch: 通过在测试时切换 DATA_DIR 到临时目录
        data_file = os.path.join(str(tmp_path), "web_sync_data.json")

        import server
        original = server.WEB_SYNC_DATA_FILE
        server.WEB_SYNC_DATA_FILE = data_file
        try:
            data = {"diaries": [{"id": 1, "title": "测试日记"}]}
            server.save_web_sync_data(data)

            with open(data_file, 'r', encoding='utf-8') as f:
                result = json.load(f)

            assert result == data
        finally:
            server.WEB_SYNC_DATA_FILE = original

    def test_get_web_sync_data_file_exists(self, tmp_path):
        """web_sync_data.json 存在时正常读取"""
        data_file = os.path.join(str(tmp_path), "web_sync_data.json")

        import server
        original = server.WEB_SYNC_DATA_FILE
        server.WEB_SYNC_DATA_FILE = data_file
        try:
            expected = {"diaries": [{"id": 1, "title": "日记1"}]}
            with open(data_file, 'w', encoding='utf-8') as f:
                json.dump(expected, f)

            result = server.get_web_sync_data()
            assert result == expected
        finally:
            server.WEB_SYNC_DATA_FILE = original

    def test_get_web_sync_data_file_missing(self, tmp_path):
        """web_sync_data.json 不存在时返回默认空列表"""
        data_file = os.path.join(str(tmp_path), "non_existent.json")

        import server
        original = server.WEB_SYNC_DATA_FILE
        server.WEB_SYNC_DATA_FILE = data_file
        try:
            result = server.get_web_sync_data()
            assert result == {'diaries': []}
        finally:
            server.WEB_SYNC_DATA_FILE = original

    def test_get_web_sync_data_corrupted(self, tmp_path):
        """web_sync_data.json 损坏时返回默认空列表（吞异常）"""
        data_file = os.path.join(str(tmp_path), "corrupted.json")
        with open(data_file, 'w', encoding='utf-8') as f:
            f.write("not valid json{{{")

        import server
        original = server.WEB_SYNC_DATA_FILE
        server.WEB_SYNC_DATA_FILE = data_file
        try:
            result = server.get_web_sync_data()
            assert result == {'diaries': []}
        finally:
            server.WEB_SYNC_DATA_FILE = original


class TestPortFinding:
    """测试 find_free_port 函数"""

    def test_find_free_port_success(self, monkeypatch):
        """monkeypatch socket 让 bind 成功，返回端口"""
        calls = []

        class FakeSocket:
            def __init__(self, *args, **kwargs):
                pass

            def bind(self, addr):
                calls.append(addr)
                # 第一次失败，第二次成功
                if len(calls) == 1:
                    raise OSError("Address already in use")

            def __enter__(self):
                return self

            def __exit__(self, *args):
                pass

        monkeypatch.setattr(socket, 'socket', FakeSocket)

        import server
        result = server.find_free_port(start_port=8080)

        assert result == 8081  # 第二次调用端口=8081
        assert len(calls) == 2

    def test_find_free_port_all_used(self, monkeypatch):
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

        monkeypatch.setattr(socket, 'socket', FakeSocket)

        import server
        result = server.find_free_port(start_port=8080, max_attempts=5)
        assert result is None


class TestRequestHandler:
    """测试 HTTP 请求处理器 - 使用 monkeypatch 模拟 IO"""

    def _make_handler(self, tmp_path, request_path='/', method='GET', body=b''):
        """
        模拟一个 JNRequestHandler 实例用于测试
        通过 monkeypatch socket/file 来避免真实网络 IO
        """
        import server

        # 设置一个假的 WEB_DIR
        web_dir = os.path.join(str(tmp_path), "web")
        os.makedirs(web_dir, exist_ok=True)

        # monkeypatch WEB_DIR
        original_web_dir = server.WEB_DIR
        server.WEB_DIR = web_dir

        try:
            # 模拟 socket/request 流
            wfile = io.BytesIO()
            rfile = io.BytesIO(body)

            request_line = f"{method} {request_path} HTTP/1.1\r\n".encode()
            if method == 'POST':
                request_line += f"Content-Length: {len(body)}\r\n".encode()
            request_line += b"\r\n"

            # mock server
            class FakeServer:
                server_address = ("", 8080)

            fake_server = FakeServer()

            # 用 MagicMock 模拟 handler 构造
            handler = server.JNRequestHandler(
                request=(request_line + body, MagicMock()),
                client_address=("127.0.0.1", 55555),
                server=fake_server,
            )

            # 手动替换 wfile / rfile（SimpleHTTPRequestHandler 会自己创建，
            # 所以我们在测试前手动改写）
            return handler, wfile, rfile
        finally:
            server.WEB_DIR = original_web_dir

    def test_handle_status_returns_ok(self, tmp_path):
        """测试 /api/sync/status 返回 {status: ok}"""
        # 直接测试 handler 方法，绕过网络 IO
        import server

        handler = object.__new__(server.JNRequestHandler)
        wfile = io.BytesIO()
        # monkeypatch wfile 为 BytesIO
        handler.wfile = MagicMock()
        written = []

        def fake_write(data):
            written.append(data)

        handler.wfile.write = fake_write

        response_code = []
        response_headers = []

        handler.send_response = lambda code: response_code.append(code)
        handler.send_header = lambda k, v: response_headers.append((k, v))
        handler.end_headers = lambda: None

        handler._handle_status()

        assert response_code == [200]
        body = json.loads(written[0])
        assert body['status'] == 'ok'
        assert body['device'] == 'JingerNote PC Server'

    def test_handle_push_data(self, tmp_path, monkeypatch):
        """测试 /api/sync/push 接收手机数据并写入文件"""
        import server

        # 重定向 SYNC_DATA_FILE 到临时目录
        tmp_file = os.path.join(str(tmp_path), "sync_data.json")
        original = server.SYNC_DATA_FILE
        server.SYNC_DATA_FILE = tmp_file
        try:
            handler = object.__new__(server.JNRequestHandler)

            written = []
            handler.wfile = MagicMock()
            handler.wfile.write = lambda d: written.append(d)
            handler.send_response = lambda code: None
            handler.send_header = lambda k, v: None
            handler.end_headers = lambda: None

            # 设置请求 headers 和 body
            test_data = {"diaries": [{"id": 1, "title": "日记1"}]}
            body = json.dumps(test_data).encode('utf-8')

            handler.headers = {'Content-Length': str(len(body))}
            handler.rfile = io.BytesIO(body)

            # monkeypatch print 避免测试输出干扰
            printed = []
            monkeypatch.setattr('builtins.print', lambda *a, **kw: printed.append(a))

            handler._handle_push_data()

            # 验证文件已写入
            with open(tmp_file, 'r', encoding='utf-8') as f:
                saved = json.load(f)

            assert saved == test_data

            # 验证响应
            response = json.loads(written[0])
            assert response['success'] is True
            assert response['count'] == 1
        finally:
            server.SYNC_DATA_FILE = original

    def test_handle_push_data_invalid_json(self, tmp_path, monkeypatch):
        """推送损坏 JSON 返回 500 错误"""
        import server

        tmp_file = os.path.join(str(tmp_path), "sync_data.json")
        original = server.SYNC_DATA_FILE
        server.SYNC_DATA_FILE = tmp_file
        try:
            handler = object.__new__(server.JNRequestHandler)

            written = []
            handler.wfile = MagicMock()
            handler.wfile.write = lambda d: written.append(d)

            response_code = []
            handler.send_response = lambda code: response_code.append(code)
            handler.send_header = lambda k, v: None
            handler.end_headers = lambda: None

            handler.headers = {'Content-Length': '20'}
            handler.rfile = io.BytesIO(b"not valid json{{{")

            monkeypatch.setattr('builtins.print', lambda *a, **kw: None)

            handler._handle_push_data()

            assert response_code == [500]
            response = json.loads(written[0])
            assert response['success'] is False
            assert 'error' in response
        finally:
            server.SYNC_DATA_FILE = original

    def test_handle_get_web_data_empty(self, tmp_path):
        """测试 /api/sync/web-data - 没有数据时返回默认空列表"""
        import server

        tmp_file = os.path.join(str(tmp_path), "web_sync_data.json")
        original = server.WEB_SYNC_DATA_FILE
        server.WEB_SYNC_DATA_FILE = tmp_file
        try:
            handler = object.__new__(server.JNRequestHandler)

            written = []
            handler.wfile = MagicMock()
            handler.wfile.write = lambda d: written.append(d)
            handler.send_response = lambda code: None
            handler.send_header = lambda k, v: None
            handler.end_headers = lambda: None

            handler._handle_get_web_data()

            response = json.loads(written[0])
            assert response == {'diaries': []}
        finally:
            server.WEB_SYNC_DATA_FILE = original

    def test_handle_save_web_data(self, tmp_path, monkeypatch):
        """测试保存 web 端同步数据"""
        import server

        tmp_file = os.path.join(str(tmp_path), "web_sync_data.json")
        original = server.WEB_SYNC_DATA_FILE
        server.WEB_SYNC_DATA_FILE = tmp_file
        try:
            handler = object.__new__(server.JNRequestHandler)

            written = []
            handler.wfile = MagicMock()
            handler.wfile.write = lambda d: written.append(d)
            handler.send_response = lambda code: None
            handler.send_header = lambda k, v: None
            handler.end_headers = lambda: None

            test_data = {"diaries": [{"id": 42, "title": "Web日记"}]}
            body = json.dumps(test_data).encode('utf-8')
            handler.headers = {'Content-Length': str(len(body))}
            handler.rfile = io.BytesIO(body)

            monkeypatch.setattr('builtins.print', lambda *a, **kw: None)

            handler._handle_save_web_data()

            # 验证写入
            with open(tmp_file, 'r', encoding='utf-8') as f:
                saved = json.load(f)
            assert saved == test_data

            # 验证响应
            response = json.loads(written[0])
            assert response['success'] is True
            assert response['count'] == 1
        finally:
            server.WEB_SYNC_DATA_FILE = original

    def test_handle_sync_page_html(self, tmp_path, monkeypatch):
        """测试 /sync 页面返回 HTML 并包含正确的 IP/端口"""
        import server

        handler = object.__new__(server.JNRequestHandler)

        written = []
        handler.wfile = MagicMock()
        handler.wfile.write = lambda d: written.append(d)

        response_code = []
        handler.send_response = lambda code: response_code.append(code)
        handler.send_header = lambda k, v: None
        handler.end_headers = lambda: None

        # monkeypatch socket.gethostbyname 返回固定 IP
        monkeypatch.setattr(socket, 'gethostname', lambda: 'testhost')
        monkeypatch.setattr(socket, 'gethostbyname', lambda h: '192.168.1.100')

        class FakeServer:
            server_address = ("", 8080)

        handler.server = FakeServer()

        handler._handle_sync_page()

        assert response_code == [200]
        html = written[0].decode('utf-8')
        assert 'JingerNote' in html
        assert '192.168.1.100:8080' in html
        assert '/api/sync/qrcode' in html

    def test_handle_qrcode_missing_param(self, tmp_path):
        """测试二维码 API 缺少 url 参数时返回 302 重定向"""
        import server

        handler = object.__new__(server.JNRequestHandler)
        handler.wfile = MagicMock()

        response_code = []
        location = []

        handler.send_response = lambda code: response_code.append(code)
        handler.send_header = lambda k, v: (
            location.append(v) if k == 'Location' else None
        )
        handler.end_headers = lambda: None

        handler.path = '/api/sync/qrcode'  # 没有 ?url= 参数

        handler._handle_qrcode()

        assert response_code == [302]
        assert len(location) == 1
        assert 'api.qrserver.com' in location[0]


class TestLogSilence:
    """测试 log_message 在异常时静默不崩溃"""

    def test_log_message_silence_error(self, monkeypatch):
        """log_message 内部异常不传递到调用方"""
        import server

        handler = object.__new__(server.JNRequestHandler)

        # 让 stdout 写操作失败
        def failing_write(data):
            raise UnicodeError("Encoding issue")

        fake_stdout = MagicMock()
        fake_stdout.buffer.write = failing_write

        monkeypatch.setattr(sys, 'stdout', fake_stdout)

        # 应该静默吞掉异常，不抛错
        handler.log_message("%s %s", "GET", "/test")
        # 没抛异常 = 测试通过
