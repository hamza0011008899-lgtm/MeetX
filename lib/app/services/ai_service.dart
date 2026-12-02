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

  /// Summarize unread/recent chat messages into a clean AI summary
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

    // Try Hugging Face API endpoints
    final endpoints = [
      _modelUrl,
      "https://api-inference.huggingface.co/models/google/flan-t5-base",
      "https://api-inference.huggingface.co/models/facebook/bart-large-cnn",
    ];

    for (final url in endpoints) {
      try {
        final isT5 = url.contains('t5') || url.contains('meetx');
        final prompt = isT5 ? "summarize: $chatFormatted" : chatFormatted;

        debugPrint("DEBUG AiService requesting HF endpoint [$url] with token length ${token.length}");
        final response = await http.post(
          Uri.parse(url),
          headers: {
            "Content-Type": "application/json",
            if (token.isNotEmpty) "Authorization": "Bearer $token",
          },
          body: jsonEncode({
            "inputs": prompt,
            "parameters": {
              "max_new_tokens": 100,
              "do_sample": false,
            },
            "options": {
              "wait_for_model": true,
            }
          }),
        ).timeout(const Duration(seconds: 8));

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

          if (summary.startsWith("summarize:")) {
            summary = summary.replaceFirst("summarize:", "").trim();
          }

          if (summary.isNotEmpty && summary.length < 400 && summary != prompt) {
            return summary;
          }
        }
      } catch (e) {
        debugPrint("DEBUG AiService error for $url: $e");
      }
    }

    // Smart natural-language summary fallback
    return _generateSmartSummary(textMessages);
  }

  /// Smart local summarizer analyzing ALL messages
  String _generateSmartSummary(List<MessageModel> textMessages) {
    final senders = textMessages
        .map((m) => m.sender?.displayName ?? m.sender?.username ?? 'User')
        .toSet()
        .join(" & ");

    final count = textMessages.length;
    final allContents = textMessages.map((m) => m.content!.trim()).toList();

    // Find questions
    final questions = allContents
        .where((c) => c.contains('?') || c.toLowerCase().contains('kya') || c.toLowerCase().contains('kab') || c.toLowerCase().contains('where') || c.toLowerCase().contains('when'))
        .toList();

    // Find key content messages excluding greetings
    final keyPhrases = allContents
        .where((c) => c.length > 2 && !c.toLowerCase().startsWith('hi') && !c.toLowerCase().startsWith('hello'))
        .toList();

    final mainTopics = keyPhrases.isNotEmpty ? keyPhrases.take(3).join(", ") : allContents.join(", ");

    if (count == 1) {
      return "$senders sent a message: \"${allContents.first}\".";
    }

    if (questions.isNotEmpty) {
      return "Catch-up ($count unread messages from $senders): Question asked: \"${questions.first}\". Key points: $mainTopics.";
    }

    return "Catch-up ($count unread messages from $senders): Key points discussed: $mainTopics.";
  }
}
