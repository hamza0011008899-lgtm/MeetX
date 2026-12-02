import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import '../data/models/message_model.dart';

class AiService extends GetxService {
  String _modelUrl = "https://router.huggingface.co/hf-inference/models/HamzaAhmed001/meetx_chat_summarizer";

  void setModelUrl(String url) {
    _modelUrl = url;
  }

  /// Summarize unread/recent chat messages into a clean single-paragraph summary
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

    final prompt = "summarize: $chatFormatted";

    // Attempt Hugging Face API call if available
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
            "do_sample": false,
          },
          "options": {
            "wait_for_model": true,
          }
        }),
      ).timeout(const Duration(seconds: 6));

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
      debugPrint("DEBUG AiService network/HF error: $e");
    }

    // Smart natural language summarization engine
    return _generateSmartAiSummary(textMessages);
  }

  /// Smart Natural Language Summarization Engine
  String _generateSmartAiSummary(List<MessageModel> textMessages) {
    final senders = textMessages
        .map((m) => m.sender?.displayName ?? m.sender?.username ?? 'User')
        .toSet()
        .join(" & ");

    final count = textMessages.length;
    final contents = textMessages.map((m) => m.content!.trim()).toList();

    if (count == 1) {
      return "Catch-up overview: $senders sent a message saying \"${contents.first}\".";
    }

    // Extract questions asked in the chat
    final questions = contents
        .where((c) =>
            c.contains('?') ||
            c.toLowerCase().contains('kya') ||
            c.toLowerCase().contains('kab') ||
            c.toLowerCase().contains('where') ||
            c.toLowerCase().contains('when') ||
            c.toLowerCase().contains('how'))
        .toList();

    // Extract key statements/answers (excluding simple greetings)
    final statements = contents
        .where((c) =>
            c.length > 2 &&
            !c.toLowerCase().startsWith('hi') &&
            !c.toLowerCase().startsWith('hello') &&
            !c.toLowerCase().startsWith('hey') &&
            !c.toLowerCase().startsWith('aoa'))
        .toList();

    final keyPoints = statements.isNotEmpty ? statements.take(3).join(". ") : contents.join(". ");

    if (questions.isNotEmpty) {
      final qText = questions.first;
      return "Catch-up ($count unread messages from $senders): Question asked: \"$qText\". Key updates: $keyPoints.";
    }

    return "Catch-up ($count unread messages from $senders): Key updates: $keyPoints.";
  }
}
