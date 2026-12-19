import 'dart:async';
import 'package:flutter/material.dart';
import 'moe_search_toolbar.dart';

/// Moe PageSearchLayout: closing the toolbar dismisses input, not the filter.
class MoePageSearch extends StatefulWidget {
  const MoePageSearch({
    super.key,
    required this.builder,
    required this.placeholder,
    required this.closeLabel,
  });
  final Widget Function(String query, VoidCallback open) builder;
  final String placeholder, closeLabel;
  @override
  State<MoePageSearch> createState() => _MoePageSearchState();
}

class _MoePageSearchState extends State<MoePageSearch> {
  final input = TextEditingController();
  final focus = FocusNode();
  Timer? debounce;
  String query = '';
  bool searching = false;
  @override
  void dispose() {
    debounce?.cancel();
    focus.dispose();
    input.dispose();
    super.dispose();
  }

  void search() {
    debounce?.cancel();
    final next = input.text.trim();
    if (next != query) setState(() => query = next);
  }

  void close() {
    focus.unfocus();
    setState(() => searching = false);
  }

  void open() {
    if (searching) {
      focus.requestFocus();
    } else {
      setState(() => searching = true);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !searching,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && searching) close();
    },
    child: Stack(
      children: [
        widget.builder(query, open),
        if (searching)
          Positioned(
            left: 20,
            right: 20,
            bottom:
                MediaQuery.viewInsetsOf(context).bottom +
                MediaQuery.paddingOf(context).bottom +
                12,
            child: MoeSearchToolbar(
              input: input,
              focusNode: focus,
              placeholder: widget.placeholder,
              closeLabel: widget.closeLabel,
              onClose: close,
              onSubmit: search,
              onChanged: (_) {
                debounce?.cancel();
                debounce = Timer(const Duration(milliseconds: 200), search);
              },
            ),
          ),
      ],
    ),
  );
}
