import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:chatapp/service/media_service.dart';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final MediaService _mediaService = MediaService();
  final AudioPlayer _audioPlayer = AudioPlayer();

  // Telegram Blue Color
  static const Color telegramBlue = Color(0xFF0088CC);
  static const Color sentMessageBg = Color(0xFFEFFFDE);
  static const Color receivedMessageBg = Colors.white;

  String? chatId;
  String? otherUserId;
  String? otherUserName;
  bool _isRecording = false;
  bool _isUploading = false;

  User? get currentUser => _auth.currentUser;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      if (args != null) {
        setState(() {
          chatId = args['chatId'];
          otherUserId = args['otherUserId'];
          otherUserName = args['otherUserName'];
        });
        _markMessagesAsRead();
      }
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  // Mark messages as read
  Future<void> _markMessagesAsRead() async {
    if (chatId == null) return;
    
    try {
      await _firestore.collection('chats').doc(chatId).update({
        'unreadCount_${currentUser?.uid}': 0,
      });
    } catch (e) {
      // Ignore
    }
  }

  // Send text message
  Future<void> _sendMessage() async {
    if (_messageController.text.trim().isEmpty || chatId == null) return;

    final messageText = _messageController.text.trim();
    _messageController.clear();

    await _sendMessageToFirestore(
      text: messageText,
      type: 'text',
    );
  }

  // Send message to Firestore
  Future<void> _sendMessageToFirestore({
    String? text,
    String? mediaUrl,
    required String type,
  }) async {
    if (chatId == null) return;

    try {
      await _firestore
          .collection('chats')
          .doc(chatId)
          .collection('messages')
          .add({
        'senderId': currentUser?.uid,
        'text': text ?? '',
        'mediaUrl': mediaUrl,
        'type': type, // text, image, video, audio, file
        'timestamp': FieldValue.serverTimestamp(),
        'read': false,
      });

      String lastMessage = text ?? '';
      if (type == 'image') lastMessage = '📷 Photo';
      if (type == 'video') lastMessage = '🎥 Video';
      if (type == 'audio') lastMessage = '🎤 Voice message';
      if (type == 'file') lastMessage = '📎 File';

      await _firestore.collection('chats').doc(chatId).update({
        'lastMessage': lastMessage,
        'lastMessageTime': FieldValue.serverTimestamp(),
        'unreadCount_$otherUserId': FieldValue.increment(1),
      });

      _scrollToBottom();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to send: $e')),
      );
    }
  }

  // Show media options
  void _showMediaOptions() {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library, color: telegramBlue),
              title: const Text('Gallery'),
              onTap: () {
                Navigator.pop(context);
                _pickImage();
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: telegramBlue),
              title: const Text('Camera'),
              onTap: () {
                Navigator.pop(context);
                _takePhoto();
              },
            ),
            ListTile(
              leading: const Icon(Icons.videocam, color: telegramBlue),
              title: const Text('Video'),
              onTap: () {
                Navigator.pop(context);
                _pickVideo();
              },
            ),
            ListTile(
              leading: const Icon(Icons.insert_drive_file, color: telegramBlue),
              title: const Text('Document'),
              onTap: () {
                Navigator.pop(context);
                _pickFile();
              },
            ),
          ],
        ),
      ),
    );
  }

  // Pick and upload image
  Future<void> _pickImage() async {
    final file = await _mediaService.pickImage();
    if (file != null) {
      await _uploadAndSendMedia(file, 'image');
    }
  }

  // Take and upload photo
  Future<void> _takePhoto() async {
    final file = await _mediaService.takePhoto();
    if (file != null) {
      await _uploadAndSendMedia(file, 'image');
    }
  }

  // Pick and upload video
  Future<void> _pickVideo() async {
    final file = await _mediaService.pickVideo();
    if (file != null) {
      await _uploadAndSendMedia(file, 'video');
    }
  }

  // Pick and upload file
  Future<void> _pickFile() async {
    final file = await _mediaService.pickFile();
    if (file != null) {
      await _uploadAndSendMedia(file, 'file');
    }
  }

  // Upload and send media
  Future<void> _uploadAndSendMedia(File file, String type) async {
    setState(() => _isUploading = true);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: CircularProgressIndicator(),
      ),
    );

    final url = await _mediaService.uploadFile(file, chatId!, type);

    if (mounted) {
      Navigator.pop(context);
      setState(() => _isUploading = false);
    }

    if (url != null) {
      await _sendMessageToFirestore(
        mediaUrl: url,
        type: type,
      );
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to upload media')),
        );
      }
    }
  }

  // Start voice recording
  Future<void> _startRecording() async {
    final started = await _mediaService.startRecording();
    if (started) {
      setState(() => _isRecording = true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Microphone permission denied')),
      );
    }
  }

  // Stop recording and send
  Future<void> _stopRecording() async {
    final file = await _mediaService.stopRecording();
    setState(() => _isRecording = false);

    if (file != null) {
      await _uploadAndSendMedia(file, 'audio');
    }
  }

  // Cancel recording
  void _cancelRecording() async {
    await _mediaService.cancelRecording();
    setState(() => _isRecording = false);
  }

  // Scroll to bottom
  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      Future.delayed(const Duration(milliseconds: 100), () {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: telegramBlue,
        foregroundColor: Colors.white,
        title: Row(
          children: [
            CircleAvatar(
              backgroundColor: Colors.white,
              radius: 18,
              child: Text(
                otherUserName?.isNotEmpty == true 
                    ? otherUserName![0].toUpperCase() 
                    : '?',
                style: const TextStyle(
                  color: telegramBlue,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    otherUserName ?? 'Chat',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Text(
                    'online',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.call),
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Voice call coming soon!')),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.more_vert),
            onPressed: () {
              _showChatMenu(context);
            },
          ),
        ],
      ),
      body: chatId == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(child: _buildMessageList()),
                if (_isRecording) _buildRecordingIndicator(),
                _buildMessageInput(),
              ],
            ),
    );
  }

  // Recording indicator
  Widget _buildRecordingIndicator() {
    return Container(
      padding: const EdgeInsets.all(16),
      color: Colors.red.shade50,
      child: Row(
        children: [
          const Icon(Icons.fiber_manual_record, color: Colors.red, size: 20),
          const SizedBox(width: 8),
          const Text('Recording...', style: TextStyle(color: Colors.red)),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: _cancelRecording,
          ),
          IconButton(
            icon: const Icon(Icons.send, color: telegramBlue),
            onPressed: _stopRecording,
          ),
        ],
      ),
    );
  }

  // Message List
  Widget _buildMessageList() {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore
          .collection('chats')
          .doc(chatId)
          .collection('messages')
          .orderBy('timestamp', descending: false)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }

        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.chat_bubble_outline, size: 80, color: Colors.grey[300]),
                const SizedBox(height: 16),
                Text(
                  'No messages yet',
                  style: TextStyle(fontSize: 16, color: Colors.grey[600]),
                ),
                const SizedBox(height: 8),
                Text(
                  'Say hi to ${otherUserName ?? 'start the conversation'}!',
                  style: TextStyle(fontSize: 14, color: Colors.grey[500]),
                ),
              ],
            ),
          );
        }

        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());

        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.all(16),
          itemCount: snapshot.data!.docs.length,
          itemBuilder: (context, index) {
            final messageDoc = snapshot.data!.docs[index];
            final messageData = messageDoc.data() as Map<String, dynamic>;
            return _buildMessageBubble(messageData, messageDoc.id);
          },
        );
      },
    );
  }

  // Message Bubble
  Widget _buildMessageBubble(Map<String, dynamic> messageData, String messageId) {
    final senderId = messageData['senderId'];
    final text = messageData['text'] ?? '';
    final mediaUrl = messageData['mediaUrl'];
    final type = messageData['type'] ?? 'text';
    final timestamp = messageData['timestamp'] as Timestamp?;
    final isMe = senderId == currentUser?.uid;

    return GestureDetector(
      onLongPress: isMe ? () => _showMessageOptions(messageId) : null,
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.7,
          ),
          decoration: BoxDecoration(
            color: isMe ? sentMessageBg : receivedMessageBg,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: isMe ? const Radius.circular(16) : const Radius.circular(4),
              bottomRight: isMe ? const Radius.circular(4) : const Radius.circular(16),
            ),
            border: isMe ? null : Border.all(color: Colors.grey[300]!),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (type == 'image' && mediaUrl != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    mediaUrl,
                    width: 200,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return const SizedBox(
                        width: 200,
                        height: 200,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    },
                  ),
                ),
              if (type == 'audio' && mediaUrl != null)
                _buildAudioPlayer(mediaUrl),
              if (type == 'video' && mediaUrl != null)
                const Row(
                  children: [
                    Icon(Icons.play_circle_outline, size: 40),
                    SizedBox(width: 8),
                    Text('Video message'),
                  ],
                ),
              if (text.isNotEmpty) ...[
                if (type != 'text') const SizedBox(height: 8),
                Text(
                  text,
                  style: const TextStyle(fontSize: 15, color: Colors.black87),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                _formatMessageTime(timestamp),
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey[600],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Audio player widget
  Widget _buildAudioPlayer(String audioUrl) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.play_arrow, color: telegramBlue),
          onPressed: () async {
            await _audioPlayer.play(UrlSource(audioUrl));
          },
        ),
        const Icon(Icons.graphic_eq, color: Colors.grey),
        const SizedBox(width: 8),
        const Text('Voice message', style: TextStyle(color: Colors.grey)),
      ],
    );
  }

  // Message Input
  Widget _buildMessageInput() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.2),
            spreadRadius: 1,
            blurRadius: 3,
            offset: const Offset(0, -1),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            IconButton(
              icon: Icon(Icons.attach_file, color: isDark ? Colors.white70 : Colors.grey),
              onPressed: _showMediaOptions,
            ),
            Expanded(
              child: TextField(
                controller: _messageController,
                style: TextStyle(color: isDark ? Colors.white : Colors.black),
                decoration: InputDecoration(
                  hintText: 'Type a message...',
                  hintStyle: TextStyle(color: isDark ? Colors.white38 : Colors.grey),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF2C2C2C) : Colors.grey[100],
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                ),
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onLongPressStart: (_) => _startRecording(),
              onLongPressEnd: (_) => _stopRecording(),
              child: IconButton(
                icon: Icon(
                  _isRecording ? Icons.stop : Icons.mic,
                  color: _isRecording ? Colors.red : (isDark ? Colors.white70 : Colors.grey),
                ),
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Hold to record voice message')),
                  );
                },
              ),
            ),
            Container(
              decoration: const BoxDecoration(
                color: telegramBlue,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(Icons.send, color: Colors.white),
                onPressed: _sendMessage,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Format message time
  String _formatMessageTime(Timestamp? timestamp) {
    if (timestamp == null) return '';

    final messageTime = timestamp.toDate();
    final now = DateTime.now();
    final difference = now.difference(messageTime);

    if (difference.inDays == 0) {
      return '${messageTime.hour.toString().padLeft(2, '0')}:${messageTime.minute.toString().padLeft(2, '0')}';
    } else if (difference.inDays == 1) {
      return 'Yesterday ${messageTime.hour.toString().padLeft(2, '0')}:${messageTime.minute.toString().padLeft(2, '0')}';
    } else {
      return '${messageTime.day}/${messageTime.month}/${messageTime.year}';
    }
  }

  // Show message options
  void _showMessageOptions(String messageId) {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: const Text('Delete Message', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(context);
                _deleteMessage(messageId);
              },
            ),
          ],
        ),
      ),
    );
  }

  // Delete message
  Future<void> _deleteMessage(String messageId) async {
    try {
      await _firestore
          .collection('chats')
          .doc(chatId)
          .collection('messages')
          .doc(messageId)
          .delete();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Message deleted')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete: $e')),
        );
      }
    }
  }

  // Show chat menu
  void _showChatMenu(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person),
              title: const Text('View Profile'),
              onTap: () {
                Navigator.pop(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.search),
              title: const Text('Search in Chat'),
              onTap: () {
                Navigator.pop(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.notifications_off),
              title: const Text('Mute Notifications'),
              onTap: () {
                Navigator.pop(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: const Text('Clear Chat', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(context);
                _clearChat();
              },
            ),
          ],
        ),
      ),
    );
  }

  // Clear chat
  Future<void> _clearChat() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear Chat'),
        content: const Text('Are you sure you want to delete all messages?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true && chatId != null) {
      try {
        final messages = await _firestore
            .collection('chats')
            .doc(chatId)
            .collection('messages')
            .get();

        for (var doc in messages.docs) {
          await doc.reference.delete();
        }

        await _firestore.collection('chats').doc(chatId).update({
          'lastMessage': '',
          'lastMessageTime': FieldValue.serverTimestamp(),
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Chat cleared successfully')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to clear chat: $e')),
          );
        }
      }
    }
  }
}