import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'dart:math' as math;
import 'oauth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/api/github_client.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.isAddingAccount = false});

  final bool isAddingAccount;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  bool _loading = false;
  String? _error;

  Future<void> _signInOAuth() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final attempt = OAuthAttempt(Uri.parse(GitHubAuthConstants.redirectUri));
      final url = attempt.authorize(
        GitHubAuthConstants.clientId,
        GitHubAuthConstants.scope,
      );
      final result = await FlutterWebAuth2.authenticate(
        url: url.toString(),
        callbackUrlScheme: attempt.redirect.scheme,
      );
      if (!mounted) return;
      final token = await GitHubClient.exchangeCodeForToken(
        attempt.accept(result),
        verifier: attempt.verifier,
      );
      if (!mounted) return;
      await ref.read(authProvider.notifier).signInWithToken(token);
      if (mounted && widget.isAddingAccount) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = signInError(
            e,
            ref.read(appPreferencesProvider).strings.isZh,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showTokenSheet() async {
    if (_loading) return;
    final s = ref.read(appPreferencesProvider).strings;
    final token = await showMoePanel<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _TokenForm(),
    );
    if (!mounted || token == null || token.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).signInWithToken(token);
      if (mounted && widget.isAddingAccount) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = signInError(error, s.isZh));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondary = YumehubColors.secondaryText(isDark);
    final contentColor = isDark ? Colors.white : Colors.black;

    return Scaffold(
      appBar: widget.isAddingAccount ? MoeBar(title: s.addAccount) : null,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxHeight = constraints.maxHeight;
            final titleInset = maxHeight < 420 ? 24.0 : maxHeight * 0.44;

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (titleInset > 24)
                        SizedBox(
                          width: double.infinity,
                          height: titleInset,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: LoginDotField(belowTitle: false),
                          ),
                        )
                      else
                        SizedBox(height: titleInset),
                      Text(
                        widget.isAddingAccount
                            ? s.addAccount
                            : (s.isZh ? '欢迎使用 Yumehub' : 'Welcome to Yumehub'),
                        style: TextStyle(
                          fontSize: 22,
                          height: 1.28,
                          fontWeight: FontWeight.w400,
                          color: contentColor,
                        ),
                      ),
                      GestureDetector(
                        onLongPress: _loading ? null : _showTokenSheet,
                        child: Text(
                          s.isZh ? '使用 GitHub 账号登录' : 'Sign in with GitHub',
                          style: TextStyle(
                            fontSize: 22,
                            height: 1.28,
                            fontWeight: FontWeight.w400,
                            color: secondary,
                          ),
                        ),
                      ),
                      if (titleInset > 24)
                        const Expanded(
                          child: SizedBox(
                            width: double.infinity,
                            child: LoginDotField(belowTitle: true),
                          ),
                        )
                      else
                        const Spacer(),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 13,
                              color: YumehubColors.errorColor(isDark),
                            ),
                          ),
                        ),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          onPressed: _loading
                              ? null
                              : GitHubAuthConstants.oauthConfigured
                              ? _signInOAuth
                              : _showTokenSheet,
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(26),
                            ),
                          ),
                          child: _loading
                              ? const CupertinoActivityIndicator()
                              : Text(
                                  GitHubAuthConstants.oauthConfigured
                                      ? (s.isZh ? '继续' : 'Continue')
                                      : s.signInWithToken,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            GestureDetector(
                              onTap: () => launchUrl(
                                Uri.parse(
                                  'https://docs.github.com/site-policy/github-terms/github-terms-of-service',
                                ),
                                mode: LaunchMode.externalApplication,
                              ),
                              child: Text(
                                s.isZh ? '服务条款' : 'Terms of Service',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: contentColor,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                            Text(
                              '  ·  ',
                              style: TextStyle(fontSize: 13, color: secondary),
                            ),
                            GestureDetector(
                              onTap: () => launchUrl(
                                Uri.parse(
                                  'https://docs.github.com/site-policy/privacy-policies/github-privacy-statement',
                                ),
                                mode: LaunchMode.externalApplication,
                              ),
                              child: Text(
                                s.isZh ? '隐私声明' : 'Privacy Statement',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: contentColor,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class LoginDotField extends StatefulWidget {
  const LoginDotField({super.key, this.belowTitle = false});

  final bool belowTitle;

  @override
  State<LoginDotField> createState() => _LoginDotFieldState();
}

class _LoginDotFieldState extends State<LoginDotField>
    with SingleTickerProviderStateMixin {
  static const _steps = 24;
  static const _stepMillis = 850;
  late final AnimationController _controller;
  late final int _seed;

  @override
  void initState() {
    super.initState();
    _seed = math.Random().nextInt(1 << 30);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _steps * _stepMillis),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).brightness == Brightness.dark
        ? Colors.white
        : Colors.black;
    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final tick = (_controller.value * _steps).floor() % _steps;
          return CustomPaint(
            painter: _DotFieldPainter(
              ink: ink,
              tick: tick,
              seed: _seed,
              belowTitle: widget.belowTitle,
            ),
          );
        },
      ),
    );
  }
}

class _Led {
  const _Led(this.center, this.start, this.duration, this.intensity);
  final Offset center;
  final int start;
  final int duration;
  final double intensity;
}

class _DotFieldPainter extends CustomPainter {
  const _DotFieldPainter({
    required this.ink,
    required this.tick,
    required this.seed,
    required this.belowTitle,
  });

  final Color ink;
  final int tick;
  final int seed;
  final bool belowTitle;
  static const _steps = 24;

  @override
  void paint(Canvas canvas, Size size) {
    const pitch = 20.0;
    const radius = pitch * 0.20;
    final columns = (size.width / pitch).floor();
    final rows = (size.height / pitch).floor();
    if (columns <= 0 || rows <= 0) return;
    final left = (size.width - (columns - 1) * pitch) / 2.0;
    final top = (size.height - (rows - 1) * pitch) / 2.0;
    final random = math.Random(seed);
    final leds = <_Led>[];

    void cluster(double x, double y, double peak, List<String> mask) {
      final col = ((columns - mask.first.length) * x).round();
      final row = ((rows - mask.length) * y).round();
      for (var dy = 0; dy < mask.length; dy++) {
        final line = mask[dy];
        for (var dx = 0; dx < line.length; dx++) {
          if (line[dx] != '#') continue;
          leds.add(
            _Led(
              Offset(left + (col + dx) * pitch, top + (row + dy) * pitch),
              random.nextInt(_steps),
              13 + random.nextInt(7),
              peak * (0.78 + random.nextDouble() * 0.22),
            ),
          );
        }
      }
    }

    if (belowTitle) {
      if (rows >= 4) {
        cluster(0.32, 0.10, 0.055, ['##.', '.##']);
        cluster(0.77, 0.56, 0.045, ['.#', '#.']);
      }
    } else {
      cluster(0.95, 0.02, 0.038, ['.#.#', '#..#', '.##.']);
      cluster(0.58, 0.28, 0.040, ['.###', '###.', '#...']);
      cluster(0.83, 0.55, 0.045, ['#', '#']);
      cluster(0.04, 0.98, 0.065, ['####.', '##.#.', '#...#']);
    }

    final paint = Paint()..style = PaintingStyle.fill;
    for (final led in leds) {
      if ((tick - led.start + _steps) % _steps < led.duration) {
        paint.color = ink.withValues(alpha: led.intensity);
        canvas.drawCircle(led.center, radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotFieldPainter oldDelegate) =>
      oldDelegate.tick != tick ||
      oldDelegate.ink != ink ||
      oldDelegate.belowTitle != belowTitle;
}

class _TokenForm extends ConsumerStatefulWidget {
  const _TokenForm();
  @override
  ConsumerState<_TokenForm> createState() => _TokenFormState();
}

class _TokenFormState extends ConsumerState<_TokenForm> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    final value = controller.text.trim();
    if (value.isNotEmpty) Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            s.signInWithToken,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            decoration: InputDecoration(
              hintText: s.tokenHint,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => submit(),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ValueListenableBuilder(
              valueListenable: controller,
              builder: (_, value, _) => FilledButton(
                onPressed: value.text.trim().isEmpty ? null : submit,
                child: Text(s.confirm),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
