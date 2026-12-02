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

  /// Summarize unread/recent chat messages into a single clean paragraph
  Future<String> summarizeMessages(List<MessageModel> messages) async {
    final token = dotenv.env['HF_TOKEN'] ?? '';

    // Filter out non-text/system messages
    final textMessages = messages
        .where((m) => m.type == 'text' && m.content != null && m.content!.trim().isNotEmpty)
        .take(25)
        .toList();

    if (textMessages.isEmpty) {
      return "No unread text messages to summarize.";
    }

    // Format chat prompt
    final chatFormatted = textMessages.map((m) {
      final name = m.sender?.displayName ?? m.sender?.username ?? 'User';
      return "$name: ${m.content}";
    }).join("\n");

    final prompt = "summarize: $chatFormatted";

    try {
      final response = await http.post(
        Uri.parse(_modelUrl),
        headers: {
          "Content-Type": "application/json",
          if (token.isNotEmpty) "Authorization": "Bearer $token",
        },
        body: jsonEncode({
          "inputs": prompt,
          "parameters": {
            "max_new_tokens": 100,
            "min_length": 10,
            "do_sample": false,
          },
          "options": {
            "wait_for_model": true,
          }
        }),
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final List decoded = jsonDecode(response.body);
        if (decoded.isNotEmpty && decoded[0]['generated_text'] != null) {
          final summary = (decoded[0]['generated_text'] as String).trim();
          if (summary.isNotEmpty) return summary;
        }
      }
    } catch (e) {
      debugPrint("DEBUG AiService API error: $e");
    }

    // Concise single paragraph fallback
    return _generateLocalParagraphSummary(textMessages);
  }

  /// Single paragraph fallback summary
  String _generateLocalParagraphSummary(List<MessageModel> textMessages) {
    final senders = textMessages
        .map((m) => m.sender?.displayName ?? m.sender?.username ?? 'User')
        .toSet()
        .join(", ");

    final count = textMessages.length;
    final lastMsg = textMessages.last.content ?? '';

    return "Catch-up summary ($count unread messages): Active conversation between $senders concluding with \"$lastMsg\".";
  }
}
