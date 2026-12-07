import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../services/api_service.dart';
import '../data/models/study_group_model.dart';
import '../providers/auth_provider.dart';
import '../providers/network_provider.dart';
import '../data/datasources/local/user_local_datasource.dart';
import '../utils/app_logger.dart';

/// Builds the study-group chat WebSocket URI from [apiBaseUrl] (e.g.
/// `https://api.dita.co.ke/api` -> `wss://api.dita.co.ke/ws/chat/<id>/?token=...`).
Uri buildStudyGroupWsUri(String apiBaseUrl, int groupId, String token) {
  final parsed = Uri.tryParse(apiBaseUrl);
  final useParsed = parsed != null && parsed.hasAuthority && parsed.host.isNotEmpty;
  final scheme = useParsed && parsed.scheme == 'http' ? 'ws' : 'wss';
  final host = useParsed ? parsed.host : 'api.dita.co.ke';
  final port = (useParsed && parsed.hasPort) ? parsed.port : null;

  return Uri(
    scheme: scheme,
    host: host,
    port: port,
    path: '/ws/chat/$groupId/',
    queryParameters: {'token': token},
  );
}

// ========== Study Groups List Provider ==========

final studyGroupsProvider = StateNotifierProvider<StudyGroupsNotifier, AsyncValue<List<StudyGroupModel>>>((ref) {
  return StudyGroupsNotifier();
});

class StudyGroupsNotifier extends StateNotifier<AsyncValue<List<StudyGroupModel>>> {
  StudyGroupsNotifier() : super(const AsyncValue.loading()) {
    loadGroups();
  }

  Future<void> loadGroups() async {
    state = const AsyncValue.loading();
    try {
      final data = await ApiService.getStudyGroups();
      final groups = data.map((json) => StudyGroupModel.fromJson(json)).toList();
      state = AsyncValue.data(groups);
    } catch (e, stackTrace) {
      state = AsyncValue.error(e, stackTrace);
    }
  }

  Future<void> joinGroup(int groupId) async {
    final success = await ApiService.joinStudyGroup(groupId);
    if (success) {
      await loadGroups();
    }
  }

  Future<void> leaveGroup(int groupId) async {
    final success = await ApiService.leaveStudyGroup(groupId);
    if (success) {
      await loadGroups();
    }
  }

  Future<void> createGroup(String name, String courseCode, String description) async {
    final result = await ApiService.createStudyGroup(name, courseCode, description);
    if (result != null) {
      await loadGroups();
    }
  }

  Future<void> deleteGroup(int groupId) async {
    final success = await ApiService.deleteStudyGroup(groupId);
    if (success) {
      await loadGroups();
    }
  }
}

// ========== Chat Provider (One per Group) ==========

enum ConnectionStatus { disconnected, connecting, connected }

final chatMessagesProvider = StateNotifierProvider.family<ChatNotifier, AsyncValue<List<GroupMessageModel>>, int>((ref, groupId) {
  return ChatNotifier(groupId, ref);
});

final chatConnectionStatusProvider = StateProvider.family<ConnectionStatus, int>((ref, groupId) {
  return ConnectionStatus.disconnected;
});

class ChatNotifier extends StateNotifier<AsyncValue<List<GroupMessageModel>>> {
  static const Duration _pingInterval = Duration(seconds: 25);
  static const Duration _connectTimeout = Duration(seconds: 15);
  static const List<int> _backoffSeconds = [3, 6, 12, 20];

  final int groupId;
  final Ref ref;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  int _connectionGen = 0;
  int _reconnectAttempts = 0;
  bool _isInitializing = false;
  final List<Map<String, String>> _messageQueue = [];
  bool _isDisposed = false;

  ChatNotifier(this.groupId, this.ref) : super(const AsyncValue.loading()) {
    // Reconnect promptly when network connectivity returns
    ref.listen<bool>(isOnlineProvider, (prev, online) {
      if (_isDisposed) return;
      if (online && prev == false && _status != ConnectionStatus.connected) {
        _reconnectAttempts = 0;
        _connectWebSocket();
      }
    });

    // If chat opened before auth state finished loading, connect once user is ready
    ref.listen<AsyncValue<dynamic>>(authProvider, (prev, next) {
      if (_isDisposed) return;
      if (next.value != null && _status == ConnectionStatus.disconnected && _channel == null) {
        _connectWebSocket();
      }
    });

    _initChat();
  }

  ConnectionStatus get _status => ref.read(chatConnectionStatusProvider(groupId));

  void _setStatus(ConnectionStatus status) {
    if (_isDisposed) return;
    if (ref.read(chatConnectionStatusProvider(groupId)) != status) {
      ref.read(chatConnectionStatusProvider(groupId).notifier).state = status;
    }
  }

  Future<void> _initChat() async {
    _isInitializing = true;
    try {
      await _loadHistory();
      await _connectWebSocket();
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _loadHistory() async {
    try {
      final historyData = await ApiService.getGroupMessages(groupId);
      final history = historyData.map((json) => GroupMessageModel.fromJson(json)).toList();
      if (!_isDisposed) {
        state = AsyncValue.data(history);
      }
    } catch (e, stackTrace) {
      if (!_isDisposed && state is! AsyncData) {
        state = AsyncValue.error(e, stackTrace);
      }
    }
  }

  Future<void> _closeCurrentChannel() async {
    final oldSub = _subscription;
    final oldChannel = _channel;
    _subscription = null;
    _channel = null;
    try {
      await oldSub?.cancel();
    } catch (_) {}
    try {
      await oldChannel?.sink.close();
    } catch (_) {}
  }

  Future<void> _connectWebSocket() async {
    if (_isDisposed) return;

    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    final user = ref.read(currentUserProvider);
    if (user == null) {
      _setStatus(ConnectionStatus.disconnected);
      return;
    }

    // Increment generation BEFORE any await so callbacks from any prior
    // socket can never overwrite the status of this new connection attempt.
    final gen = ++_connectionGen;
    await _closeCurrentChannel();
    if (_isDisposed || gen != _connectionGen) return;

    _setStatus(ConnectionStatus.connecting);

    // Tokens are stored in FlutterSecureStorage (stripped from Hive cache for security).
    final token = await UserLocalDataSource().getAccessToken();
    if (_isDisposed || gen != _connectionGen) return;

    if (token == null || token.isEmpty) {
      AppLogger.error('No access token available for WebSocket auth. User must be logged in.');
      _setStatus(ConnectionStatus.disconnected);
      return;
    }

    final uri = buildStudyGroupWsUri(ApiService.baseUrl, groupId, token);
    AppLogger.debug('Connecting to Study Group Chat WS for group $groupId (${uri.scheme}://${uri.host}${uri.path})');

    WebSocketChannel? channel;
    try {
      channel = kIsWeb
          ? WebSocketChannel.connect(uri)
          : IOWebSocketChannel.connect(
              uri,
              pingInterval: _pingInterval,
              connectTimeout: _connectTimeout,
            );
      _channel = channel;

      // Wait for the actual WebSocket 101 handshake instead of marking connected optimistically
      await channel.ready.timeout(_connectTimeout);
      if (_isDisposed || gen != _connectionGen || _channel != channel) {
        try {
          await channel.sink.close();
        } catch (_) {}
        return;
      }

      _subscription = channel.stream.listen(
        (event) {
          if (_isDisposed || gen != _connectionGen || _channel != channel) return;
          _handleIncomingEvent(event);
        },
        onError: (err) {
          if (_isDisposed || gen != _connectionGen || _channel != channel) return;
          AppLogger.error('WebSocket error for group $groupId', error: err);
          _handleDisconnect(gen, channel!);
        },
        onDone: () {
          if (_isDisposed || gen != _connectionGen || _channel != channel) return;
          AppLogger.warning(
            'WebSocket closed for group $groupId (code: ${channel?.closeCode}, reason: ${channel?.closeReason})',
          );
          _handleDisconnect(gen, channel!);
        },
        cancelOnError: true,
      );

      _reconnectAttempts = 0;
      _setStatus(ConnectionStatus.connected);
      _flushMessageQueue();
    } catch (e, stack) {
      if (_isDisposed || gen != _connectionGen) return;
      AppLogger.error('WebSocket handshake failed for group $groupId', error: e, stackTrace: stack);
      if (_channel == channel) {
        _channel = null;
      }
      try {
        await channel?.sink.close();
      } catch (_) {}
      _setStatus(ConnectionStatus.disconnected);
      _scheduleReconnect();
    }
  }

  void _handleIncomingEvent(dynamic event) {
    try {
      final decoded = json.decode(event.toString());
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['type'] == 'pong') return;

      final username = decoded['username']?.toString();
      final content = decoded['message']?.toString();
      if (username == null || content == null) return;

      final newMessage = GroupMessageModel(
        id: DateTime.now().millisecondsSinceEpoch,
        username: username,
        content: content,
        timestamp: DateTime.now(),
      );

      state.whenData((currentMessages) {
        if (!_isDisposed) {
          state = AsyncValue.data([...currentMessages, newMessage]);
        }
      });

      _setStatus(ConnectionStatus.connected);
    } catch (e) {
      AppLogger.error('Error parsing WebSocket message', error: e);
    }
  }

  void _handleDisconnect(int gen, WebSocketChannel closedChannel) {
    if (_isDisposed || gen != _connectionGen || _channel != closedChannel) return;
    _subscription = null;
    _channel = null;
    _setStatus(ConnectionStatus.disconnected);
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_isDisposed) return;
    if (_reconnectTimer?.isActive ?? false) return; // Prevent duplicate reconnect storms

    final idx = _reconnectAttempts.clamp(0, _backoffSeconds.length - 1);
    final delaySecs = _backoffSeconds[idx];
    _reconnectAttempts++;

    AppLogger.info('Scheduling WebSocket reconnect for group $groupId in ${delaySecs}s');
    _reconnectTimer = Timer(Duration(seconds: delaySecs), () {
      _reconnectTimer = null;
      if (!_isDisposed && _status == ConnectionStatus.disconnected) {
        _connectWebSocket();
      }
    });
  }

  /// Called when re-entering the chat screen or resuming from background.
  void ensureConnected() {
    if (_isDisposed || _isInitializing) return;
    if (_status == ConnectionStatus.disconnected) {
      _reconnectAttempts = 0;
      _loadHistory();
      _connectWebSocket();
    }
  }

  void sendMessage(String text) {
    if (_isDisposed || text.trim().isEmpty) return;

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final data = {
      'message': text,
      'username': user.username,
    };

    if (_channel != null && _status == ConnectionStatus.connected) {
      try {
        _channel!.sink.add(json.encode(data));
      } catch (e) {
        AppLogger.error('Error sending message', error: e);
        _messageQueue.add(data);
        _setStatus(ConnectionStatus.disconnected);
        _scheduleReconnect();
      }
    } else {
      _messageQueue.add(data);
      AppLogger.info('Message queued. Connection status: $_status');
      if (_status == ConnectionStatus.disconnected) {
        _reconnectAttempts = 0;
        _connectWebSocket();
      }
    }
  }

  void _flushMessageQueue() {
    if (_messageQueue.isEmpty || _channel == null) return;

    AppLogger.info('Flushing ${_messageQueue.length} queued messages');
    final pending = List<Map<String, String>>.from(_messageQueue);
    _messageQueue.clear();
    for (final message in pending) {
      try {
        _channel?.sink.add(json.encode(message));
      } catch (e) {
        AppLogger.error('Error flushing queued message', error: e);
        _messageQueue.add(message);
      }
    }
  }

  void retryConnection() {
    if (_isDisposed) return;
    AppLogger.info('Manual retry connection initiated for group $groupId');
    _reconnectAttempts = 0;
    _connectWebSocket();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _connectionGen++;
    _reconnectTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    super.dispose();
  }
}
