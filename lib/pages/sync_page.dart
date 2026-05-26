import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/diary_service.dart';
import '../models/diary.dart';

/// 同步页面
/// 手机输入电脑地址或扫码，双向同步日记数据
class SyncPage extends StatefulWidget {
  const SyncPage({super.key});

  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  final TextEditingController _urlController = TextEditingController();
  bool _isLoading = false;
  String? _status;
  bool _statusSuccess = false;
  bool _showScanner = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  /// 处理扫码结果
  void _onDetect(BarcodeCapture capture) {
    final Barcode? barcode = capture.barcodes.firstOrNull;
    final String? code = barcode?.rawValue;
    if (code != null && code.isNotEmpty) {
      setState(() {
        _urlController.text = code;
        _showScanner = false;
      });
    }
  }

  /// 推送数据到电脑
  Future<void> _pushDataToServer() async {
    final serverUrl = _urlController.text.trim();
    if (serverUrl.isEmpty) {
      setState(() {
        _status = '请输入电脑地址或扫描二维码';
        _statusSuccess = false;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _status = '正在连接电脑...';
      _statusSuccess = false;
    });

    try {
      // 1. 测试连接
      final uri = Uri.parse(serverUrl);
      final statusUrl = uri.replace(path: '/api/sync/status');
      final statusClient = HttpClient();
      final statusReq = await statusClient.getUrl(statusUrl);
      final statusRes = await statusReq.close();
      final statusBody = await statusRes.transform(utf8.decoder).join();
      final statusData = jsonDecode(statusBody);
      statusClient.close();

      if (statusData['status'] != 'ok') {
        throw Exception('电脑端服务未就绪');
      }

      if (mounted) {
        setState(() {
          _status = '连接成功，正在发送数据...';
        });
      }

      // 2. 获取所有日记
      final diaries = await DiaryService.getDiaries();
      if (diaries.isEmpty) {
        setState(() {
          _status = '没有日记数据可同步';
          _statusSuccess = false;
          _isLoading = false;
        });
        return;
      }

      final data = {
        'version': '1.0',
        'exportTime': DateTime.now().toIso8601String(),
        'diaries': diaries.map((d) => d.toMap()).toList(),
      };

      // 3. 推送到电脑
      final pushUrl = uri.replace(path: '/api/sync/push');
      final pushClient = HttpClient();
      final pushReq = await pushClient.postUrl(pushUrl);
      pushReq.headers.set('Content-Type', 'application/json');
      pushReq.write(jsonEncode(data));
      final pushRes = await pushReq.close();
      final pushBody = await pushRes.transform(utf8.decoder).join();
      final pushData = jsonDecode(pushBody);
      pushClient.close();

      if (pushData['success'] == true) {
        if (mounted) {
          setState(() {
            _status = '同步成功！已发送 ${pushData['count']} 条日记到电脑';
            _statusSuccess = true;
          });
        }
      } else {
        throw Exception(pushData['error'] ?? '推送失败');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = '同步失败: $e';
          _statusSuccess = false;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// 从电脑拉取数据
  Future<void> _pullDataFromServer() async {
    final serverUrl = _urlController.text.trim();
    if (serverUrl.isEmpty) {
      setState(() {
        _status = '请输入电脑地址或扫描二维码';
        _statusSuccess = false;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _status = '正在连接电脑...';
      _statusSuccess = false;
    });

    try {
      // 1. 测试连接
      final uri = Uri.parse(serverUrl);
      final statusUrl = uri.replace(path: '/api/sync/status');
      final statusClient = HttpClient();
      final statusReq = await statusClient.getUrl(statusUrl);
      final statusRes = await statusReq.close();
      await statusRes.transform(utf8.decoder).join();
      statusClient.close();

      if (mounted) {
        setState(() {
          _status = '连接成功，正在获取数据...';
        });
      }

      // 2. 获取web端数据
      final webDataUrl = uri.replace(path: '/api/sync/web-data');
      final webDataClient = HttpClient();
      final webDataReq = await webDataClient.getUrl(webDataUrl);
      final webDataRes = await webDataReq.close();
      final webDataBody = await webDataRes.transform(utf8.decoder).join();
      final webData = jsonDecode(webDataBody);
      webDataClient.close();

      final diaries = (webData['diaries'] as List)
          .map((item) => Diary.fromMap(item))
          .toList();

      if (diaries.isEmpty) {
        setState(() {
          _status = '电脑端暂无数据，请先在电脑保存';
          _statusSuccess = false;
        });
        return;
      }

      // 显示确认对话框
      if (!mounted) return;
      final result = await showDialog<String>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('同步数据'),
            content: Text('从电脑接收到 ${diaries.length} 条日记。\n\n请选择导入方式：'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, 'cancel'),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'merge'),
                child: const Text('合并（保留现有）'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'replace'),
                child: const Text('替换（清空现有）'),
              ),
            ],
          );
        },
      );

      if (result == null || result == 'cancel') {
        setState(() {
          _status = '已取消';
        });
        return;
      }

      setState(() {
        _status = '正在导入...';
      });

      if (result == 'replace') {
        await DiaryService.clearAllDiaries();
      }

      int added = 0;
      final localDiaries = await DiaryService.getDiaries();
      final localUuids = localDiaries.map((d) => d.uuid).toSet();

      for (final diary in diaries) {
        if (result == 'replace' || !localUuids.contains(diary.uuid)) {
          await DiaryService.addDiary(diary);
          added++;
        }
      }

      setState(() {
        _status = '导入成功！共 $added 条日记';
        _statusSuccess = true;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入成功，共 $added 条日记')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = '同步失败: $e';
          _statusSuccess = false;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_showScanner) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('扫描二维码'),
          backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        ),
        body: MobileScanner(
          onDetect: _onDetect,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('数据同步'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '🔗 连接电脑',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _urlController,
                      decoration: InputDecoration(
                        labelText: '电脑地址',
                        hintText: 'http://192.168.1.xxx:8080',
                        prefixIcon: const Icon(Icons.link),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.qr_code_scanner),
                          onPressed: () {
                            setState(() {
                              _showScanner = true;
                            });
                          },
                        ),
                      ),
                      keyboardType: TextInputType.url,
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () {
                        setState(() {
                          _showScanner = true;
                        });
                      },
                      icon: const Icon(Icons.qr_code),
                      label: const Text('扫描二维码'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '📱 手机 → 电脑',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text('发送手机日记到电脑'),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _isLoading ? null : _pushDataToServer,
                      icon: const Icon(Icons.upload),
                      label: const Text('发送数据到电脑'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        minimumSize: const Size(double.infinity, 48),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '💻 电脑 → 手机',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text('从电脑获取日记到手机'),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _isLoading ? null : _pullDataFromServer,
                      icon: const Icon(Icons.download),
                      label: const Text('从电脑获取数据'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        minimumSize: const Size(double.infinity, 48),
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '📋 使用说明',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    const Text('1. 在电脑上运行「启动服务器.bat」'),
                    const SizedBox(height: 8),
                    const Text('2. 在电脑浏览器打开 /sync 页面'),
                    const SizedBox(height: 8),
                    const Text('3. 手机点击「扫描二维码」扫描电脑屏幕'),
                    const SizedBox(height: 8),
                    const Text('4. 选择同步方向发送或获取数据'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            if (_isLoading)
              const Center(
                child: Column(
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('正在处理...'),
                  ],
                ),
              )
            else if (_status != null)
              Card(
                color: _statusSuccess ? Colors.green[50] : Colors.red[50],
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    children: [
                      Icon(
                        _statusSuccess ? Icons.check_circle : Icons.error,
                        color: _statusSuccess ? Colors.green : Colors.red,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _status!,
                          style: TextStyle(
                            color: _statusSuccess ? Colors.green[700] : Colors.red[700],
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
