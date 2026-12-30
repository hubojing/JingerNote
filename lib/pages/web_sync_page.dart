import 'dart:convert';
import 'dart:html' as html;
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../models/diary.dart';
import '../services/diary_service.dart';

/// Web 端同步页面
/// 从电脑服务器获取手机推送的日记数据并导入
/// 同时保存web端数据到服务器供手机同步
class WebSyncPage extends StatefulWidget {
  const WebSyncPage({super.key});

  @override
  State<WebSyncPage> createState() => _WebSyncPageState();
}

class _WebSyncPageState extends State<WebSyncPage> {
  bool _isLoading = false;
  String? _status;
  bool _statusSuccess = false;

  /// 保存web端数据到服务器
  Future<void> _saveWebDataToServer() async {
    setState(() {
      _isLoading = true;
      _status = '正在保存web端数据...';
      _statusSuccess = false;
    });

    try {
      final diaries = await DiaryService.getDiaries();
      final data = {
        'version': '1.0',
        'exportTime': DateTime.now().toIso8601String(),
        'diaries': diaries.map((d) => d.toMap()).toList(),
      };

      final response = await html.HttpRequest.request(
        '/api/sync/save-web',
        method: 'POST',
        sendData: jsonEncode(data),
        requestHeaders: {'Content-Type': 'application/json'},
      );

      final result = jsonDecode(response.responseText!);
      if (result['success'] == true) {
        setState(() {
          _status = '已保存 ${result['count']} 条日记到服务器';
          _statusSuccess = true;
        });
      } else {
        throw Exception(result['error'] ?? '保存失败');
      }
    } catch (e) {
      setState(() {
        _status = '保存失败: $e';
        _statusSuccess = false;
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  /// 导入同步数据
  Future<void> _importSyncData() async {
    setState(() {
      _isLoading = true;
      _status = '正在获取同步数据...';
      _statusSuccess = false;
    });

    try {
      // 从电脑服务器获取手机推送的数据
      final response = await html.HttpRequest.request(
        '/api/sync/receive',
        method: 'GET',
      );

      final data = jsonDecode(response.responseText!);
      final diaries = (data['diaries'] as List)
          .map((item) => Diary.fromMap(item))
          .toList();

      if (diaries.isEmpty) {
        setState(() {
          _status = '暂无同步数据，请先在手机上同步';
          _statusSuccess = false;
        });
        return;
      }

      // 显示确认对话框
      final result = await showDialog<String>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('导入同步数据'),
            content: Text('从手机接收到 ${diaries.length} 条日记。\n\n请选择导入方式：'),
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

      // 导入成功后，保存更新后的数据到服务器
      await _saveWebDataToServer();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入成功，共 $added 条日记')),
        );
      }
    } catch (e) {
      setState(() {
        _status = '导入失败: $e';
        _statusSuccess = false;
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('与手机同步'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              color: Colors.blue.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    const Row(
                      children: [
                        Icon(LucideIcons.qrCode, color: Colors.blue, size: 32),
                        SizedBox(width: 8),
                        Text(
                          '扫码同步',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: Image.network(
                        '/api/sync/qrcode?url=${Uri.base.origin}',
                        width: 200,
                        height: 200,
                        errorBuilder: (context, error, stackTrace) {
                          return Container(
                            width: 200,
                            height: 200,
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.grey),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(LucideIcons.qrCode, size: 48, color: Colors.grey),
                                  SizedBox(height: 8),
                                  Text('请先启动服务器', style: TextStyle(color: Colors.grey)),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      Uri.base.origin,
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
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
                    const Text('从手机导入日记到电脑'),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _isLoading ? null : _importSyncData,
                      icon: const Icon(LucideIcons.download),
                      label: const Text('从手机导入数据'),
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
                    const Text('保存电脑日记到服务器，供手机同步'),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _isLoading ? null : _saveWebDataToServer,
                      icon: const Icon(LucideIcons.upload),
                      label: const Text('保存数据到服务器'),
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
                    const Text('1. 点击「保存数据到服务器」，将电脑日记保存'),
                    const SizedBox(height: 8),
                    const Text('2. 手机打开「同步到电脑」'),
                    const SizedBox(height: 8),
                    const Text('3. 扫描上方二维码'),
                    const SizedBox(height: 8),
                    const Text('4. 在手机选择「从电脑同步」'),
                    const SizedBox(height: 8),
                    const Text('5. 手机发送数据后，点击「从手机导入」'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            if (_isLoading)
              const Center(child: Column(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('正在处理...'),
                ],
              ))
            else if (_status != null)
              Card(
                color: _statusSuccess ? Colors.green[50] : Colors.red[50],
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    children: [
                      Icon(
                        _statusSuccess ? LucideIcons.checkCircle : LucideIcons.alertCircle,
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
