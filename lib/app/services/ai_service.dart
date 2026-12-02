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

  /// Summarize unread/recent chat messages into a clean 1-sentence AI summary
  Future<String> summarizeMessages(List<MessageModel> messages) async {
    final token = dotenv.env['HF_TOKEN'] ?? '';

    // Filter out non-text/system messages
    final textMessages = messages
        .where((m) => m.type == 'text' && m.content != null && m.content!.trim().isNotEmpty)
        .toList();

    if (textMessages.isEmpty) {
      return "No unread text messages to summarize.";
    }

    // Format chat dialogue
    final chatFormatted = textMessages.map((m) {
      final name = m.sender?.displayName ?? m.sender?.username ?? 'User';
      return "$name: ${m.content}";
    }).join("\n");

    // Instruction prompt for Instruct / T5 / BART models
    final prompt = "Briefly summarize what was discussed in this chat in 1 short sentence:\n\n$chatFormatted\n\nSummary:";

    final endpoints = [
      _modelUrl,
      "https://api-inference.huggingface.co/models/google/flan-t5-large",
      "https://api-inference.huggingface.co/models/google/flan-t5-base",
      "https://api-inference.huggingface.co/models/facebook/bart-large-cnn",
    ];

    for (final url in endpoints) {
      try {
        debugPrint("DEBUG AiService requesting summary from $url");
        final response = await http.post(
          Uri.parse(url),
          headers: {
            "Content-Type": "application/json",
            if (token.isNotEmpty) "Authorization": "Bearer $token",
          },
          body: jsonEncode({
            "inputs": prompt,
            "parameters": {
              "max_new_tokens": 80,
              "temperature": 0.3,
            },
            "options": {
              "wait_for_model": true,
            }
          }),
        ).timeout(const Duration(seconds: 10));

        debugPrint("DEBUG AiService response [$url] status: ${response.statusCode}, body: ${response.body}");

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

          if (summary.contains("Summary:")) {
            summary = summary.split("Summary:").last.trim();
          }

          if (summary.isNotEmpty && summary != prompt && summary.length < 300) {
            return summary;
          }
        }
      } catch (e) {
        debugPrint("DEBUG AiService error for $url: $e");
      }
    }

    // Local summary generator fallback
    return _generateIntelligentSummary(textMessages);
  }

  /// Natural language summary generator fallback
  String _generateIntelligentSummary(List<MessageModel> textMessages) {
    final senders = textMessages
        .map((m) => m.sender?.displayName ?? m.sender?.username ?? 'User')
        .toSet()
        .join(" & ");

    final count = textMessages.length;
    final firstMsg = textMessages.first.content ?? '';
    final lastMsg = textMessages.last.content ?? '';

    if (count == 1) {
      return "$senders sent a message: \"$firstMsg\".";
    }

    return "Catch-up overview ($count unread messages from $senders): Discussion started with \"$firstMsg\" and ended with \"$lastMsg\".";
  }
}
