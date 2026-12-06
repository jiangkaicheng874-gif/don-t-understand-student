import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

const String kXiaozhiAsset = 'assets/images/xiaozhi.png';

/// 不懂同学形象（透明底 PNG，按高度等比缩放）
class XiaozhiImage extends StatelessWidget {
  const XiaozhiImage({super.key, this.height = 140, this.width});

  final double height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      kXiaozhiAsset,
      height: height,
      width: width,
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => Icon(Icons.image_not_supported_outlined,
          size: height * 0.5, color: AppColors.secondary),
    );
  }
}

/// 圆形头像：裁到头部区域
class XiaozhiAvatar extends StatelessWidget {
  const XiaozhiAvatar(
      {super.key, this.size = 44, this.background = AppColors.brandTint});

  final double size;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: ColoredBox(
          color: background,
          child: Image.asset(
            kXiaozhiAsset,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -0.55),
            filterQuality: FilterQuality.medium,
          ),
        ),
      ),
    );
  }
}
