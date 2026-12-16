import 'package:flutter/material.dart';

import 'brand_mark.dart';

class DrawerTopLine extends StatelessWidget {
  const DrawerTopLine({super.key, this.height = 19});

  final double height;

  @override
  Widget build(BuildContext context) => BrandLockup(height: height);
}
