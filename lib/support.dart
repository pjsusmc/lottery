import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Settings for the "Support this app" link on the website.
///
/// Paste your Ko-fi page address between the quotes, for example
///   const tipUrl = 'https://ko-fi.com/yourname';
/// Leave it empty to hide the link. It only appears on the web version:
/// app-store apps have their own rules about payment links.
const tipUrl = 'https://ko-fi.com/lotterypicker';

/// Text on the link.
const tipLabel = 'Enjoying this? Buy me a coffee';

/// GoatCounter site code (same as in web/index.html). The visit count shows
/// on the website once "Allow using the visitor counter" is turned on in
/// GoatCounter's settings; until then nothing is shown.
const goatCounterCode = 'lotterypicker';

/// "1,234 visits" from GoatCounter's public counter, web version only.
class VisitCount extends StatefulWidget {
  const VisitCount({super.key});

  @override
  State<VisitCount> createState() => _VisitCountState();
}

class _VisitCountState extends State<VisitCount> {
  String? _count;

  @override
  void initState() {
    super.initState();
    if (kIsWeb && goatCounterCode.isNotEmpty) _fetch();
  }

  Future<void> _fetch() async {
    try {
      final r = await http
          .get(Uri.parse('https://$goatCounterCode.goatcounter.com/counter/TOTAL.json'))
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return; // counter setting off: show nothing
      final c = (jsonDecode(r.body) as Map<String, dynamic>)['count'];
      if (c != null && mounted) setState(() => _count = '$c'.trim());
    } catch (_) {
      // blocked by an ad blocker or offline: show nothing
    }
  }

  @override
  Widget build(BuildContext context) => _count == null
      ? const SizedBox.shrink()
      : Center(
          child: Text('$_count visits',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
        );
}
