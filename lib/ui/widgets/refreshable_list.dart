import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:flutter/material.dart';
import 'package:yumehub/core/network/access_error.dart';
import 'moe_skeleton.dart';
import 'state_views.dart';

/// The key identifies the data source. A refresh replaces the list only once
/// the request succeeds, so the scrollable and its children survive a retry.
class RefreshableList<T> extends StatefulWidget {
  const RefreshableList({
    super.key,
    required this.load,
    required this.empty,
    required this.error,
    required this.retry,
    required this.builder,
    this.placeholder = const SkeletonRows(),
  }) : slots = null;

  /// A paged surface owns its own skeletons; do not crossfade a second,
  /// viewport-sized list on top of the individual card transitions.
  const RefreshableList.slots({
    super.key,
    required this.load,
    required this.empty,
    required this.error,
    required this.retry,
    required Widget Function(List<T>?) builder,
  }) : slots = builder,
       builder = null,
       placeholder = const SizedBox.shrink();
  final Future<List<T>> Function() load;
  final String error, retry;
  final Widget empty, placeholder;
  final Widget Function(List<T>)? builder;
  final Widget Function(List<T>?)? slots;
  @override
  State<RefreshableList<T>> createState() => _RefreshableListState<T>();
}

class _RefreshableListState<T> extends State<RefreshableList<T>> {
  List<T>? _items;
  bool _failed = false;
  bool _loading = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final items = await widget.load();
      if (mounted) setState(() => _items = items);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (accessLost(error)) _items = null;
        _failed = true;
      });
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null && _failed) {
      return ErrorRetryView(
        message: widget.error,
        retryLabel: widget.retry,
        onRetry: _load,
      );
    }
    if (items != null && items.isEmpty) return widget.empty;
    final slots = widget.slots;
    final body = items == null && slots == null
        ? null
        : Column(
            children: [
              Expanded(
                child: MoeRefresh(
                  onRefresh: _load,
                  child: slots != null ? slots(items) : widget.builder!(items!),
                ),
              ),
              if (_failed)
                SafeArea(
                  top: false,
                  child: TextButton(
                    onPressed: _load,
                    child: Text('${widget.error} · ${widget.retry}'),
                  ),
                ),
            ],
          );
    if (slots != null) return body!;
    return SkeletonSwap(
      placeholder: SkeletonPage(child: widget.placeholder),
      child: body,
    );
  }
}
