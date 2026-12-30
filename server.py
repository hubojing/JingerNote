#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
JingerNote Web Server
- 托管 Flutter Web 应用
- 提供同步 API，接收手机端推送的日记数据
- 提供二维码供手机扫描
- 支持双向同步
"""
import http.server
import socketserver
import os
import socket
import json
import urllib.parse
import urllib.request
import io
import sys

# 获取脚本所在目录
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
WEB_DIR = os.path.join(SCRIPT_DIR, "build", "web")

# 读取配置文件
CONFIG_FILE = os.path.join(SCRIPT_DIR, "config.json")
DEFAULT_DATA_DIR = r"K:\JingerNote数据"
DATA_DIR = DEFAULT_DATA_DIR

try:
    if os.path.exists(CONFIG_FILE):
        with open(CONFIG_FILE, 'r', encoding='utf-8') as f:
            config = json.load(f)
            DATA_DIR = config.get("data_directory", DEFAULT_DATA_DIR)
except Exception as e:
    print(f"读取配置文件失败，使用默认目录: {e}")

SYNC_DATA_FILE = os.path.join(DATA_DIR, "sync_data.json")
WEB_SYNC_DATA_FILE = os.path.join(DATA_DIR, "web_sync_data.json")

# 确保数据目录存在
if not os.path.exists(DATA_DIR):
    os.makedirs(DATA_DIR)

# 保存web端数据用于同步
def save_web_sync_data(data):
    try:
        with open(WEB_SYNC_DATA_FILE, 'w', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
    except:
        pass

# 获取web端同步数据
def get_web_sync_data():
    try:
        if os.path.exists(WEB_SYNC_DATA_FILE):
            with open(WEB_SYNC_DATA_FILE, 'r', encoding='utf-8') as f:
                return json.load(f)
    except:
        pass
    return {'diaries': []}

class JNRequestHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=WEB_DIR, **kwargs)

    def end_headers(self):
        if self.path.endswith('.html'):
            self.send_header('Content-Type', 'text/html; charset=utf-8')
        elif self.path.endswith('.js'):
            self.send_header('Content-Type', 'application/javascript; charset=utf-8')
        elif self.path.endswith('.json'):
            self.send_header('Content-Type', 'application/json; charset=utf-8')
        elif self.path.endswith('.css'):
            self.send_header('Content-Type', 'text/css; charset=utf-8')
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        super().end_headers()

    def do_OPTIONS(self):
        self.send_response(200)
        self.end_headers()

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path

        # 同步 API
        if path == '/api/sync/receive':
            self._handle_get_sync_data()
            return
        if path == '/api/sync/status':
            self._handle_status()
            return
        if path == '/api/sync/web-data':
            self._handle_get_web_data()
            return
        if path == '/sync':
            self._handle_sync_page()
            return
        if path.startswith('/api/sync/qrcode'):
            self._handle_qrcode()
            return

        # 默认: 静态文件
        super().do_GET()

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path

        if path == '/api/sync/push':
            self._handle_push_data()
            return
        if path == '/api/sync/save-web':
            self._handle_save_web_data()
            return

        self.send_response(404)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.end_headers()
        self.wfile.write(json.dumps({'error': 'Not Found'}).encode('utf-8'))

    def _handle_status(self):
        """状态检查"""
        data = json.dumps({'status': 'ok', 'device': 'JingerNote PC Server'})
        self.send_response(200)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.end_headers()
        self.wfile.write(data.encode('utf-8'))

    def _handle_push_data(self):
        """接收手机推送的日记数据"""
        try:
            content_length = int(self.headers.get('Content-Length', 0))
            body = self.rfile.read(content_length)
            data = json.loads(body.decode('utf-8'))

            diaries = data.get('diaries', [])
            count = len(diaries)

            # 保存到文件
            with open(SYNC_DATA_FILE, 'w', encoding='utf-8') as f:
                json.dump(data, f, ensure_ascii=False, indent=2)

            print(f"  [SYNC] Received {count} diaries from phone")

            result = json.dumps({'success': True, 'count': count})
            self.send_response(200)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.end_headers()
            self.wfile.write(result.encode('utf-8'))
        except Exception as e:
            result = json.dumps({'success': False, 'error': str(e)})
            self.send_response(500)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.end_headers()
            self.wfile.write(result.encode('utf-8'))

    def _handle_get_sync_data(self):
        """获取已接收的同步数据"""
        try:
            if os.path.exists(SYNC_DATA_FILE):
                with open(SYNC_DATA_FILE, 'r', encoding='utf-8') as f:
                    data = f.read()
            else:
                data = json.dumps({'diaries': [], 'message': 'No data yet'})

            self.send_response(200)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.end_headers()
            self.wfile.write(data.encode('utf-8'))
        except Exception as e:
            result = json.dumps({'error': str(e)})
            self.send_response(500)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.end_headers()
            self.wfile.write(result.encode('utf-8'))

    def _handle_save_web_data(self):
        """保存web端数据供手机同步"""
        try:
            content_length = int(self.headers.get('Content-Length', 0))
            body = self.rfile.read(content_length)
            data = json.loads(body.decode('utf-8'))

            save_web_sync_data(data)
            count = len(data.get('diaries', []))
            print(f"  [SYNC] Saved {count} diaries from web")

            result = json.dumps({'success': True, 'count': count})
            self.send_response(200)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.end_headers()
            self.wfile.write(result.encode('utf-8'))
        except Exception as e:
            result = json.dumps({'success': False, 'error': str(e)})
            self.send_response(500)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.end_headers()
            self.wfile.write(result.encode('utf-8'))

    def _handle_get_web_data(self):
        """获取web端数据给手机同步"""
        try:
            data = get_web_sync_data()
            self.send_response(200)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.end_headers()
            self.wfile.write(json.dumps(data).encode('utf-8'))
        except Exception as e:
            result = json.dumps({'error': str(e)})
            self.send_response(500)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.end_headers()
            self.wfile.write(result.encode('utf-8'))

    def _handle_sync_page(self):
        """显示同步页面（带二维码）"""
        hostname = socket.gethostname()
        try:
            local_ip = socket.gethostbyname(hostname)
        except:
            local_ip = "127.0.0.1"
        
        port = self.server.server_address[1]
        sync_url = f"http://{local_ip}:{port}"
        
        qr_api_url = f"/api/sync/qrcode?url={urllib.parse.quote(sync_url)}"
        
        html = f'''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>JingerNote 同步</title>
<style>
* {{ margin: 0; padding: 0; box-sizing: border-box; }}
body {{ 
    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; 
    background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
    min-height: 100vh; 
    display: flex; 
    justify-content: center; 
    align-items: center;
    padding: 20px;
}}
.card {{ 
    background: white; 
    border-radius: 24px; 
    padding: 40px; 
    max-width: 450px; 
    width: 100%; 
    box-shadow: 0 20px 60px rgba(0,0,0,0.3); 
    text-align: center; 
}}
h1 {{ color: #333; margin-bottom: 8px; font-size: 28px; }}
.subtitle {{ color: #666; font-size: 14px; margin-bottom: 24px; }}
.qr-container {{ 
    background: #f8f9fa; 
    border-radius: 16px; 
    padding: 24px; 
    margin: 24px 0;
    display: inline-block;
}}
.url-box {{
    background: #f0f0f0;
    border-radius: 12px;
    padding: 16px;
    margin: 16px 0;
    word-break: break-all;
    font-family: monospace;
    color: #333;
}}
.btn {{ 
    display: block; 
    width: 100%; 
    padding: 16px; 
    margin: 8px 0; 
    border: none; 
    border-radius: 12px; 
    font-size: 16px; 
    font-weight: 600;
    cursor: pointer; 
    text-decoration: none;
    transition: transform 0.2s, box-shadow 0.2s;
}}
.btn:hover {{ transform: translateY(-2px); box-shadow: 0 4px 12px rgba(0,0,0,0.15); }}
.btn-primary {{ background: #667eea; color: white; }}
.btn-secondary {{ background: #f0f0f0; color: #333; }}
.info {{ margin-top: 24px; font-size: 13px; color: #888; line-height: 1.6; }}
.steps {{ text-align: left; margin-top: 16px; }}
.steps li {{ margin: 8px 0; color: #555; }}
</style>
</head>
<body>
<div class="card">
  <h1>🔗 JingerNote 同步</h1>
  <p class="subtitle">扫码连接手机与电脑</p>
  
  <div class="qr-container">
    <img id="qrcode" src="{qr_api_url}" width="200" height="200" alt="二维码" onerror="this.style.display='none'; this.nextElementSibling.style.display='flex';" />
    <div id="qr-fallback" style="display:none; width:200px;height:200px;flex-direction:column;align-items:center;justify-content:center;color:#666;font-size:14px;border:2px dashed #ccc;border-radius:8px;">
      <div style="font-size:24px;margin-bottom:8px;">📱</div>
      <div>请手动输入地址</div>
    </div>
  </div>
  
  <div class="url-box">{sync_url}</div>
  
  <a href="/" class="btn btn-secondary">← 返回应用</a>
  
  <div class="info">
    <p><strong>同步步骤：</strong></p>
    <ol class="steps">
      <li>在手机上打开 JingerNote</li>
      <li>进入「同步到电脑」页面</li>
      <li>点击「扫描二维码」</li>
      <li>扫描上方二维码</li>
      <li>选择同步方向</li>
    </ol>
    <p style="margin-top: 16px; color: #2e7d32;">
      💡 数据仅在本地 Wi-Fi 传输，安全可靠
    </p>
  </div>
</div>
</body>
</html>'''
        
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.end_headers()
        self.wfile.write(html.encode('utf-8'))

    def _handle_qrcode(self):
        """生成二维码图片"""
        try:
            parsed = urllib.parse.urlparse(self.path)
            params = urllib.parse.parse_qs(parsed.query)
            url = params.get('url', [''])[0]
            
            if not url:
                raise ValueError("Missing url parameter")
            
            try:
                import qrcode
                import io
                qr = qrcode.QRCode(version=1, box_size=10, border=1)
                qr.add_data(url)
                qr.make(fit=True)
                img = qr.make_image(fill_color="black", back_color="white")
                
                buf = io.BytesIO()
                img.save(buf, format='PNG')
                buf.seek(0)
                
                self.send_response(200)
                self.send_header('Content-Type', 'image/png')
                self.send_header('Content-Length', buf.getbuffer().nbytes)
                self.end_headers()
                self.wfile.write(buf.getvalue())
            except ImportError:
                google_url = f"https://chart.googleapis.com/chart?chs=200x200&cht=qr&chl={urllib.parse.quote(url)}&choe=UTF-8"
                try:
                    with urllib.request.urlopen(google_url, timeout=5) as response:
                        data = response.read()
                    self.send_response(200)
                    self.send_header('Content-Type', 'image/png')
                    self.send_header('Content-Length', len(data))
                    self.end_headers()
                    self.wfile.write(data)
                except:
                    raise Exception("Cannot generate QR code")
                    
        except Exception as e:
            self.send_response(302)
            self.send_header('Location', 'https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=' + urllib.parse.quote('http://localhost:8080'))
            self.end_headers()

    def log_message(self, format, *args):
        try:
            message = format % args
            sys.stdout.buffer.write(message.encode('utf-8') + b'\n')
            sys.stdout.buffer.flush()
        except:
            pass

import sys

def find_free_port(start_port=8080, max_attempts=10):
    for port in range(start_port, start_port + max_attempts):
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
                s.bind(('', port))
                return port
        except OSError:
            continue
    return None

if __name__ == "__main__":
    os.chdir(WEB_DIR)

    port = find_free_port()
    if port is None:
        print("[ERROR] No available port found!")
        input("Press Enter to exit...")
        exit(1)

    # 获取本机 IP
    hostname = socket.gethostname()
    try:
        local_ip = socket.gethostbyname(hostname)
    except:
        local_ip = "127.0.0.1"

    with socketserver.TCPServer(("", port), JNRequestHandler) as httpd:
        print("=" * 50)
        print("  JingerNote Web Server")
        print("=" * 50)
        print(f"  Local:  http://localhost:{port}")
        print(f"  Sync:   http://localhost:{port}/sync")
        print(f"  Phone:  http://{local_ip}:{port}")
        print("=" * 50)
        print("  Phone scans QR code to sync")
        print("  Press Ctrl+C to stop")
        print("=" * 50)

        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            print("\nServer stopped")
