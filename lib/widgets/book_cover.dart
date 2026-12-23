import 'package:material_ui/material_ui.dart';

class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.coverId,
    this.width = 48,
    this.height = 72,
  });

  final int? coverId;
  final double width;
  final double height;

  Widget _placeholder(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(child: Icon(Icons.menu_book_outlined)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = coverId;

    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: id == null
            ? _placeholder(context)
            : Image.network(
                'https://covers.openlibrary.org/'
                'b/id/$id-M.jpg?default=false',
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
