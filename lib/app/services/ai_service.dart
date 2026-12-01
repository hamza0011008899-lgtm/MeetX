import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import '../data/models/message_model.dart';

class AiService extends GetxService {
  String _modelUrl = "https://api-inference.huggingface.co/models/meetx_chat_summarizer";

  String get _apiToken => dotenv.env['HF_TOKEN'] ?? '';

  void setModelUrl(String url) {
    _modelUrl = url;
  }

  /// Summarize recent chat messages into key bullet points
  Future<String> summarizeMessages(List<MessageModel> messages) async {
    // Filter out non-text/system messages
    final textMessages = messages
        .where((m) => m.type == 'text' && m.content != null && m.content!.isNotEmpty)
        .take(20)
        .toList();

    if (textMessages.isEmpty) {
      return "No text messages available to summarize.";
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
          if (_apiToken.isNotEmpty) "Authorization": "Bearer $_apiToken",
        },
        body: jsonEncode({
          "inputs": prompt,
          "parameters": {
            "max_length": 128,
            "min_length": 15,
            "do_sample": false,
          }
        }),
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final List decoded = jsonDecode(response.body);
        if (decoded.isNotEmpty && decoded[0]['generated_text'] != null) {
          final summary = decoded[0]['generated_text'] as String;
          return summary.trim();
        }
      } else if (response.statusCode == 503) {
        return "⚡ AI Model is warming up on cloud server. Please try again in 10 seconds.";
      }
    } catch (e) {
      debugPrint("DEBUG AiService API error: $e");
    }

    // Smart Fallback Extractor if model is initializing on free Hugging Face tier
    return _generateLocalFallbackSummary(textMessages);
  }

  /// Local fallback summary extractor for instant offline response
  String _generateLocalFallbackSummary(List<MessageModel> textMessages) {
    final Map<String, int> participantCounts = {};
    for (final m in textMessages) {
      final name = m.sender?.displayName ?? m.sender?.username ?? 'User';
      participantCounts[name] = (participantCounts[name] ?? 0) + 1;
    }

    final topParticipants = participantCounts.keys.take(3).join(", ");
    final lastMsg = textMessages.last;
    final lastSender = lastMsg.sender?.displayName ?? lastMsg.sender?.username ?? 'User';

    return "⚡ Catch-Up Summary:\n"
        "• Discussion active between $topParticipants.\n"
        "• Total ${textMessages.length} unread messages caught up.\n"
        "• Latest update from $lastSender: \"${lastMsg.content}\"";
  }
}
