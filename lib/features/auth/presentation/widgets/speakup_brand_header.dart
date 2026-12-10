import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';

/// Top brand header matching the Stitch Login and Register designs.
class SpeakUpBrandHeader extends StatelessWidget {
  const SpeakUpBrandHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.18),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: const CustomPaint(
            size: Size(30, 30),
            painter: _SpeakUpLogoPainter(),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'SpeakUp',
          style: textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.primary,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Speak English with confidence',
          textAlign: TextAlign.center,
          style: textTheme.bodyLarge?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _SpeakUpLogoPainter extends CustomPainter {
  const _SpeakUpLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scaleX = size.width / 32.0;
    final scaleY = size.height / 32.0;
    canvas.save();
    canvas.scale(scaleX, scaleY);

    // Speech bubble shape in accent teal.
    final bubblePath = Path()
      ..moveTo(16, 4)
      ..cubicTo(9.373, 4, 4, 8.925, 4, 15)
      ..cubicTo(4, 17.79, 5.138, 20.335, 7.012, 22.267)
      ..lineTo(5.5, 27.5)
      ..lineTo(11.088, 25.433)
      ..cubicTo(12.6, 25.8, 14.27, 26, 16, 26)
      ..cubicTo(22.627, 26, 28, 21.075, 28, 15)
      ..cubicTo(28, 8.925, 22.627, 4, 16, 4)
      ..close();

    canvas.drawPath(
      bubblePath,
      Paint()..color = AppColors.accentTeal,
    );

    // Three white soundwave bars inside the speech bubble.
    final barPaint = Paint()..color = Colors.white;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(14.5, 10, 3, 10),
        const Radius.circular(1.5),
      ),
      barPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(10, 12.5, 3, 5),
        const Radius.circular(1.5),
      ),
      barPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(19, 12.5, 3, 5),
        const Radius.circular(1.5),
      ),
      barPaint,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Crisp vector Google 'G' mark for the Google Sign-In button.
class GoogleMarkIcon extends StatelessWidget {
  const GoogleMarkIcon({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _GoogleMarkPainter(),
    );
  }
}

class _GoogleMarkPainter extends CustomPainter {
  const _GoogleMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.18;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: (size.width - stroke) / 2,
    );

    Paint arcPaint(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(rect, -0.25, 1.35, false, arcPaint(const Color(0xFF4285F4)));
    canvas.drawArc(rect, 1.1, 1.15, false, arcPaint(const Color(0xFF34A853)));
    canvas.drawArc(rect, 2.25, 1.0, false, arcPaint(const Color(0xFFFBBC05)));
    canvas.drawArc(rect, 3.25, 2.25, false, arcPaint(const Color(0xFFEA4335)));

    // Horizontal bar of the G.
    canvas.drawLine(
      Offset(size.width * 0.52, size.height * 0.5),
      Offset(size.width * 0.94, size.height * 0.5),
      Paint()
        ..color = const Color(0xFF4285F4)
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
