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

  /// Summarize unread/recent chat messages using Hugging Face AI models
  Future<String> summarizeMessages(List<MessageModel> messages) async {
    final token = dotenv.env['HF_TOKEN'] ?? '';

    // Filter out non-text/system messages
    final textMessages = messages
        .where((m) => m.type == 'text' && m.content != null && m.content!.trim().isNotEmpty)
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

    final endpoints = [
      _modelUrl,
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
              "max_new_tokens": 120,
              "min_length": 10,
              "do_sample": false,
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

          if (summary.isNotEmpty && !summary.toLowerCase().startsWith("summarize:")) {
            return summary;
          }
        }
      } catch (e) {
        debugPrint("DEBUG AiService error for $url: $e");
      }
    }

    // Local summary generator if network is offline
    return _generateIntelligentSummary(textMessages);
  }

  /// Natural language summary generator fallback
  String _generateIntelligentSummary(List<MessageModel> textMessages) {
    final senders = textMessages
        .map((m) => m.sender?.displayName ?? m.sender?.username ?? 'User')
        .toSet()
        .join(" & ");

    final count = textMessages.length;
    final snippetList = textMessages.map((m) {
      final name = m.sender?.displayName ?? m.sender?.username ?? 'User';
      return "$name mentioned \"${m.content}\"";
    }).join("; ");

    return "Catch-up overview ($count unread messages from $senders): $snippetList.";
  }
}
