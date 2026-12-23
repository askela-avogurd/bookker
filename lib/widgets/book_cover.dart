import 'package:material_ui/material_ui.dart';

class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    this.coverId,
    this.coverUrl,
    this.width = 48,
    this.height = 72,
  });

  final int? coverId;
  final String? coverUrl;
  final double width;
  final double height;

  String? get _imageUrl {
    final value = coverUrl?.trim();

    if (value != null && value.isNotEmpty) {
      final uri = Uri.tryParse(value);

      if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
        return uri.toString();
      }
    }

    final id = coverId;

    if (id != null && id > 0) {
      return 'https://covers.openlibrary.org/'
          'b/id/$id-M.jpg?default=false';
    }

    return null;
  }

  Widget _placeholder(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(child: Icon(Icons.menu_book_outlined)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = _imageUrl;

    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: imageUrl == null
            ? _placeholder(context)
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) {
                    return child;
                  }

                  return _placeholder(context);
                },
                errorBuilder: (context, error, stackTrace) {
                  return _placeholder(context);
                },
              ),
      ),
    );
  }
}
