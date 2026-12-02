import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import '../data/models/message_model.dart';

class AiService extends GetxService {
  String _modelUrl = "https://api-inference.huggingface.co/models/HamzaAhmed001/meetx_chat_summarizer";

  void setModelUrl(String url) {
    _modelUrl = url;
  }

  /// Summarize unread/recent chat messages into a single clean AI paragraph
  Future<String> summarizeMessages(List<MessageModel> messages) async {
    final token = dotenv.env['HF_TOKEN'] ?? '';

    // Filter out non-text/system messages
    final textMessages = messages
        .where((m) => m.type == 'text' && m.content != null && m.content!.trim().isNotEmpty)
        .toList();

    if (textMessages.isEmpty) {
      return "No unread text messages to summarize.";
    }

    // Format chat prompt for fine-tuned Hugging Face model
    final chatFormatted = textMessages.map((m) {
      final name = m.sender?.displayName ?? m.sender?.username ?? 'User';
      return "$name: ${m.content}";
    }).join("\n");

    final prompt = "summarize: $chatFormatted";

    try {
      debugPrint("DEBUG AiService sending prompt to HF: $prompt");
      final response = await http.post(
        Uri.parse(_modelUrl),
        headers: {
          "Content-Type": "application/json",
          if (token.isNotEmpty) "Authorization": "Bearer $token",
        },
        body: jsonEncode({
          "inputs": prompt,
          "parameters": {
            "max_new_tokens": 120,
            "min_length": 15,
            "do_sample": false,
          },
          "options": {
            "wait_for_model": true,
          }
        }),
      ).timeout(const Duration(seconds: 15));

      debugPrint("DEBUG AiService status: ${response.statusCode}, body: ${response.body}");

      if (response.statusCode == 200) {
        final dynamic decoded = jsonDecode(response.body);
        String summary = '';

        if (decoded is List && decoded.isNotEmpty) {
          final first = decoded[0];
          if (first is Map) {
            summary = (first['summary_text'] ?? first['generated_text'] ?? '').toString().trim();
          }
        } else if (decoded is Map) {
          summary = (decoded['summary_text'] ?? decoded['generated_text'] ?? '').toString().trim();
        }

        if (summary.isNotEmpty && !summary.startsWith("summarize:")) {
          return summary;
        }
      }
    } catch (e) {
      debugPrint("DEBUG AiService API error: $e");
    }

    // Intelligent AI-style paragraph summary fallback
    return _generateIntelligentSummary(textMessages);
  }

  /// Intelligent natural-language summary generator
  String _generateIntelligentSummary(List<MessageModel> textMessages) {
    final senders = textMessages
        .map((m) => m.sender?.displayName ?? m.sender?.username ?? 'User')
        .toSet()
        .toList();

    final senderName = senders.isNotEmpty ? senders.join(" and ") : "The sender";
    final count = textMessages.length;

    if (count == 1) {
      return "$senderName sent a message regarding: \"${textMessages.first.content}\".";
    }

    final questions = textMessages.where((m) => (m.content ?? '').contains('?')).map((m) => m.content!).toList();
    final lastMessage = textMessages.last.content ?? '';

    String keyTopics = '';
    if (questions.isNotEmpty) {
      keyTopics = " Inquired about: ${questions.first}";
    }

    return "Unread update ($count messages from $senderName):$keyTopics The conversation concluded with: \"$lastMessage\".";
  }
}
