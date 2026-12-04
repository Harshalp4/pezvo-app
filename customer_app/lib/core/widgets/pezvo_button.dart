import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/app_text_styles.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

enum PezvoButtonType { primary, outline, ghost, danger }

class PezvoButton extends StatelessWidget {
  const PezvoButton({
    super.key,
    required this.label,
    this.onPressed,
    this.type = PezvoButtonType.primary,
    this.isLoading = false,
    this.isDisabled = false,
    this.icon,
    this.trailingIcon,
    this.width,
    this.height = 48,
    this.borderRadius = 10,
    this.padding,
  });

  final String label;
  final VoidCallback? onPressed;
  final PezvoButtonType type;
  final bool isLoading;
  final bool isDisabled;
  final IconData? icon;
  final IconData? trailingIcon;
  final double? width;
  final double height;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  bool get _isInteractive => !isDisabled && !isLoading && onPressed != null;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width ?? double.infinity,
      height: height,
      child: _buildButton(context),
    );
  }

  Widget _buildButton(BuildContext context) {
    switch (type) {
      case PezvoButtonType.primary:
        return _PrimaryButton(
          label: label,
          onPressed: _isInteractive ? onPressed : null,
          isLoading: isLoading,
          isDisabled: isDisabled,
          icon: icon,
          trailingIcon: trailingIcon,
          borderRadius: borderRadius,
          padding: padding,
        );
      case PezvoButtonType.outline:
        return _OutlineButton(
          label: label,
          onPressed: _isInteractive ? onPressed : null,
          isLoading: isLoading,
          isDisabled: isDisabled,
          icon: icon,
          trailingIcon: trailingIcon,
          borderRadius: borderRadius,
          padding: padding,
        );
      case PezvoButtonType.ghost:
        return _GhostButton(
          label: label,
          onPressed: _isInteractive ? onPressed : null,
          isLoading: isLoading,
          isDisabled: isDisabled,
          icon: icon,
          trailingIcon: trailingIcon,
          borderRadius: borderRadius,
          padding: padding,
        );
      case PezvoButtonType.danger:
        return _DangerButton(
          label: label,
          onPressed: _isInteractive ? onPressed : null,
          isLoading: isLoading,
          isDisabled: isDisabled,
          icon: icon,
          trailingIcon: trailingIcon,
          borderRadius: borderRadius,
          padding: padding,
        );
    }
  }
}

// =============================================================================
// Primary Button — cyan gradient fill
// =============================================================================

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    this.onPressed,
    required this.isLoading,
    required this.isDisabled,
    this.icon,
    this.trailingIcon,
    required this.borderRadius,
    this.padding,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isDisabled;
  final IconData? icon;
  final IconData? trailingIcon;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  bool get _inactive => isDisabled || (onPressed == null && !isLoading);

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        // Primary CTAs carry the logo blue (green stays the app accent).
        gradient:
            _inactive
                ? null
                : const LinearGradient(
                  colors: [AppColors.brandBlue, AppColors.brandBlueDark],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
        color: _inactive ? context.colors.border : null,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(borderRadius),
          splashColor: Colors.white.withOpacity(0.15),
          highlightColor: Colors.white.withOpacity(0.08),
          child: Padding(
            padding:
                padding ??
                const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            child: _ButtonContent(
              label: label,
              isLoading: isLoading,
              icon: icon,
              trailingIcon: trailingIcon,
              // White reads cleanly on the dark-navy fill in both themes.
              textColor:
                  _inactive ? context.colors.textSecondary : Colors.white,
              loadingColor: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Outline Button — transparent with cyan border
// =============================================================================

class _OutlineButton extends StatelessWidget {
  const _OutlineButton({
    required this.label,
    this.onPressed,
    required this.isLoading,
    required this.isDisabled,
    this.icon,
    this.trailingIcon,
    required this.borderRadius,
    this.padding,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isDisabled;
  final IconData? icon;
  final IconData? trailingIcon;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    // Buttons carry the logo blue (green stays the app accent).
    final borderColor =
        isDisabled ? context.colors.textHint : AppColors.brandBlue;
    final textColor =
        isDisabled ? context.colors.textHint : AppColors.brandBlue;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor, width: 1.5),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(borderRadius),
          splashColor: AppColors.brandBlue.withOpacity(0.1),
          highlightColor: AppColors.brandBlue.withOpacity(0.06),
          child: Padding(
            padding:
                padding ??
                const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            child: _ButtonContent(
              label: label,
              isLoading: isLoading,
              icon: icon,
              trailingIcon: trailingIcon,
              textColor: textColor,
              loadingColor: context.colors.primary,
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Ghost Button — transparent with cyan text
// =============================================================================

class _GhostButton extends StatelessWidget {
  const _GhostButton({
    required this.label,
    this.onPressed,
    required this.isLoading,
    required this.isDisabled,
    this.icon,
    this.trailingIcon,
    required this.borderRadius,
    this.padding,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isDisabled;
  final IconData? icon;
  final IconData? trailingIcon;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final textColor =
        isDisabled ? context.colors.textHint : AppColors.brandBlue;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(borderRadius),
        splashColor: AppColors.brandBlue.withOpacity(0.1),
        highlightColor: AppColors.brandBlue.withOpacity(0.06),
        child: Padding(
          padding:
              padding ??
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: _ButtonContent(
            label: label,
            isLoading: isLoading,
            icon: icon,
            trailingIcon: trailingIcon,
            textColor: textColor,
            loadingColor: context.colors.primary,
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Danger Button — red fill
// =============================================================================

class _DangerButton extends StatelessWidget {
  const _DangerButton({
    required this.label,
    this.onPressed,
    required this.isLoading,
    required this.isDisabled,
    this.icon,
    this.trailingIcon,
    required this.borderRadius,
    this.padding,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isDisabled;
  final IconData? icon;
  final IconData? trailingIcon;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  bool get _inactive => isDisabled || (onPressed == null && !isLoading);

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _inactive ? context.colors.border : AppColors.red,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(borderRadius),
          splashColor: Colors.white.withOpacity(0.15),
          highlightColor: Colors.white.withOpacity(0.08),
          child: Padding(
            padding:
                padding ??
                const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            child: _ButtonContent(
              label: label,
              isLoading: isLoading,
              icon: icon,
              trailingIcon: trailingIcon,
              textColor:
                  _inactive
                      ? context.colors.textSecondary
                      : context.colors.textPrimary,
              loadingColor: context.colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Shared button content
// =============================================================================

class _ButtonContent extends StatelessWidget {
  const _ButtonContent({
    required this.label,
    required this.isLoading,
    this.icon,
    this.trailingIcon,
    required this.textColor,
    required this.loadingColor,
  });

  final String label;
  final bool isLoading;
  final IconData? icon;
  final IconData? trailingIcon;
  final Color textColor;
  final Color loadingColor;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            valueColor: AlwaysStoppedAnimation<Color>(loadingColor),
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, color: textColor, size: 18),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            style: AppTextStyles.button.copyWith(color: textColor),
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
        if (trailingIcon != null) ...[
          const SizedBox(width: 8),
          Icon(trailingIcon, color: textColor, size: 18),
        ],
      ],
    );
  }
}
