import 'dart:convert';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'sms_bill_parser.dart';

class EmailBillService {
  static final _googleSignIn = GoogleSignIn(
    scopes: ['https://www.googleapis.com/auth/gmail.readonly'],
  );

  static Future<List<ParsedSmsBill>> fetchBillsFromGmail() async {
    final account = await _googleSignIn.signIn();
    if (account == null) {
      throw Exception('Google sign-in cancelled');
    }

    final authHeaders = await account.authHeaders;
    final query = Uri.encodeQueryComponent(
      '(credit card OR statement OR bill due OR electricity bill OR broadband bill OR payment received OR payment successful OR thank you for your payment) newer_than:60d',
    );
    final listUri = Uri.parse(
      'https://gmail.googleapis.com/gmail/v1/users/me/messages?q=$query&maxResults=25',
    );

    final listRes = await http.get(listUri, headers: authHeaders);
    if (listRes.statusCode != 200) {
      throw Exception('Gmail API error (${listRes.statusCode}): ${listRes.body}');
    }

    final listJson = jsonDecode(listRes.body) as Map<String, dynamic>;
    final messages = (listJson['messages'] as List<dynamic>?) ?? [];
    if (messages.isEmpty) return [];

    final List<String> snippets = [];
    for (final msg in messages.take(15)) {
      final id = (msg as Map<String, dynamic>)['id'] as String?;
      if (id == null) continue;
      final msgUri = Uri.parse(
        'https://gmail.googleapis.com/gmail/v1/users/me/messages/$id?format=metadata&metadataHeaders=Subject&metadataHeaders=From',
      );
      final msgRes = await http.get(msgUri, headers: authHeaders);
      if (msgRes.statusCode == 200) {
        final msgJson = jsonDecode(msgRes.body) as Map<String, dynamic>;
        final snippet = (msgJson['snippet'] as String? ?? '').trim();
        if (snippet.isNotEmpty) {
          snippets.add(snippet);
        }
      }
    }

    if (snippets.isEmpty) return [];
    return SmsBillParser.parseFromText(snippets.join('\n\n'));
  }

  static final _paymentRegex = RegExp(
    r'(payment\s*(?:of|for)?\s*(?:rs\.?|inr|₹).*?(?:received|successful|credited|processed)|thank\s*you\s*for\s*(?:your\s*)?payment|bill\s*paid)',
    caseSensitive: false,
  );

  static Future<List<ParsedSmsBill>> fetchPaymentEmails() async {
    final account = await _googleSignIn.signIn();
    if (account == null) return [];

    final authHeaders = await account.authHeaders;
    final query = Uri.encodeQueryComponent(
      '(payment received OR payment successful OR thank you for your payment OR bill paid) newer_than:30d',
    );
    final listUri = Uri.parse(
      'https://gmail.googleapis.com/gmail/v1/users/me/messages?q=$query&maxResults=15',
    );

    final listRes = await http.get(listUri, headers: authHeaders);
    if (listRes.statusCode != 200) return [];

    final listJson = jsonDecode(listRes.body) as Map<String, dynamic>;
    final messages = (listJson['messages'] as List<dynamic>?) ?? [];
    if (messages.isEmpty) return [];

    final List<String> paymentSnippets = [];
    for (final msg in messages.take(10)) {
      final id = (msg as Map<String, dynamic>)['id'] as String?;
      if (id == null) continue;
      final msgUri = Uri.parse(
        'https://gmail.googleapis.com/gmail/v1/users/me/messages/$id?format=metadata',
      );
      final msgRes = await http.get(msgUri, headers: authHeaders);
      if (msgRes.statusCode == 200) {
        final msgJson = jsonDecode(msgRes.body) as Map<String, dynamic>;
        final snippet = (msgJson['snippet'] as String? ?? '').trim();
        if (snippet.isNotEmpty && _paymentRegex.hasMatch(snippet)) {
          paymentSnippets.add(snippet);
        }
      }
    }

    if (paymentSnippets.isEmpty) return [];
    return SmsBillParser.parseFromText(paymentSnippets.join('\n\n'));
  }
}
