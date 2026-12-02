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
            "min_length": 10,
            "do_sample": false,
          },
          "options": {
            "wait_for_model": true,
          }
        }),
      ).timeout(const Duration(seconds: 15));

      debugPrint("DEBUG AiService response status: ${response.statusCode}, body: ${response.body}");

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

        if (summary.isNotEmpty) {
          return summary;
        }
      }
    } catch (e) {
      debugPrint("DEBUG AiService API error: $e");
    }

    // Local fallback if HF model is cold/offline
    return _generateLocalParagraphSummary(textMessages);
  }

  /// Single paragraph fallback summary
  String _generateLocalParagraphSummary(List<MessageModel> textMessages) {
    final senders = textMessages
        .map((m) => m.sender?.displayName ?? m.sender?.username ?? 'User')
        .toSet()
        .join(", ");

    final count = textMessages.length;
    final contents = textMessages.map((m) => m.content!).join(". ");

    if (count == 1) {
      return "Unread message from $senders: \"${textMessages.first.content}\".";
    }

    return "Unread summary ($count messages from $senders): $contents";
  }
}
