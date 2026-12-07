import 'package:flutter/material.dart';

import '../models/food_contracts.dart';
import '../state/app_settings.dart';
import '../theme/app_colors.dart';

const kDefaultBanner = AssetImage('assets/img/banner_default.jpg');

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, this.size = 52});

  static const defaultPhoto = AssetImage('assets/img/profile_default.jpg');

  final double size;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final bytes = appSettings.profilePhoto;
    final photoUrl = FoodRepository.instance.account.photoUrl;

    final ImageProvider image;
    if (bytes != null) {
      image = MemoryImage(bytes);
    } else if (photoUrl.isNotEmpty && (photoUrl.startsWith('http://') || photoUrl.startsWith('https://'))) {
      image = NetworkImage(photoUrl);
    } else {
      image = defaultPhoto;
    }

    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: gc.bgRaised, shape: BoxShape.circle),
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: gc.border),
      ),
      child: Image(
        image: image,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const Image(image: defaultPhoto, fit: BoxFit.cover),
      ),
    );
  }
}
