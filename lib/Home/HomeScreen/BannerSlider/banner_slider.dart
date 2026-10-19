import 'package:cached_network_image/cached_network_image.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';

class BannerSlider extends StatefulWidget {
  const BannerSlider({super.key});

  @override
  _BannerSliderState createState() => _BannerSliderState();
}

class _BannerSliderState extends State<BannerSlider> {
  final List<String> bannerImages = [
    'https://cdn.vidnexaplayer.com/images/img1.webp',
    'https://cdn.vidnexaplayer.com/images/img2.webp',
    'https://cdn.vidnexaplayer.com/images/img3.webp',
    'https://cdn.vidnexaplayer.com/images/img4.webp',
    'https://cdn.vidnexaplayer.com/images/img5.webp',
  ];

  int _currentIndex = 0;

  /// Width : height of the slide. Make new banners at this ratio
  /// (e.g. 2960 × 800) — `BoxFit.fill` below stretches anything else.
  static const double _bannerAspect = 3.7;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        CarouselSlider(
          options: CarouselOptions(
            // Height from the slide's width, so the box keeps the same
            // ratio on every screen. A slide is 99% of the screen less its
            // 5px margins.
            height: (MediaQuery.sizeOf(context).width * 0.99 - 10) / _bannerAspect,
            autoPlay: true,
            autoPlayInterval: const Duration(seconds: 3),
            autoPlayAnimationDuration: const Duration(milliseconds: 800),
            autoPlayCurve: Curves.fastOutSlowIn,
            enlargeCenterPage: true,
            viewportFraction: 0.99,
            enableInfiniteScroll: true,
            onPageChanged: (index, reason) {
              setState(() {
                _currentIndex = index;
              });
            },
          ),
          items: bannerImages.map((imageUrl) {
            return Builder(
              builder: (BuildContext context) {
                return Container(
                  width: MediaQuery.of(context).size.width,
                  margin: const EdgeInsets.symmetric(horizontal: 5.0),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8.0),
                    child: CachedNetworkImage(
                      imageUrl: imageUrl,
                      // Fill: the whole banner always shows, stretched to the
                      // box. Banners made at _bannerAspect show undistorted.
                      fit: BoxFit.fill,
                      placeholder: (context, url) => const Center(child: CircularProgressIndicator()),
                      errorWidget: (context, url, error) => const Icon(Icons.error),
                    ),
                  ),
                );
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        SmoothPageIndicator(
          controller: PageController(initialPage: _currentIndex),
          count: bannerImages.length,
          effect: WormEffect(
            dotHeight: 5.sp,
            dotWidth: 10.sp,
            activeDotColor: Colors.blue,
            dotColor: Colors.grey.shade400,
            spacing: 3.sp,
          ),
        ),
      ],
    );
  }
}