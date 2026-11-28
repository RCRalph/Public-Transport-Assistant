import 'package:flutter/material.dart';
import 'package:public_transport_assistant/map_view/stop_picker_field.dart';

class RouteSelectorCard extends StatelessWidget {
  const RouteSelectorCard({
    super.key,
    required this.origin,
    required this.destination,
    required this.departureTimeLabel,
    required this.onTimeTap,
    required this.onResetTime,
    required this.onOriginTap,
    required this.onDestinationTap,
    required this.onClearOrigin,
    required this.onClearDestination,
    required this.onSwap,
    required this.onSearch,
    this.isSearching = false,
  });

  final String? origin;
  final String? destination;
  final String departureTimeLabel;
  final VoidCallback onTimeTap;
  final VoidCallback onResetTime;
  final VoidCallback onOriginTap;
  final VoidCallback onDestinationTap;
  final VoidCallback? onClearOrigin;
  final VoidCallback? onClearDestination;
  final VoidCallback? onSwap;
  final VoidCallback? onSearch;
  final bool isSearching;

  static const double _gap = 8;
  static const double _trailingWidth = 48;

  @override
  Widget build(BuildContext context) {
    final sameStopSelected =
        origin != null && destination != null && origin == destination;
    final canSearch =
        origin != null &&
        destination != null &&
        !sameStopSelected &&
        !isSearching &&
        onSearch != null;
    final theme = Theme.of(context);
    final pillShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
    );

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StopPickerField(
                          hint: 'Select origin stop',
                          icon: Icons.trip_origin,
                          value: origin,
                          onTap: onOriginTap,
                          onClear: onClearOrigin,
                        ),
                        const SizedBox(height: _gap),
                        StopPickerField(
                          hint: 'Select destination stop',
                          icon: Icons.location_on,
                          value: destination,
                          onTap: onDestinationTap,
                          onClear: onClearDestination,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: _gap),
                  SizedBox(
                    width: _trailingWidth,
                    child: IconButton.filledTonal(
                      onPressed: onSwap,
                      icon: const Icon(Icons.swap_vert),
                      tooltip: 'Swap stops',
                      style: IconButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: _gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: onTimeTap,
                      borderRadius: BorderRadius.circular(12),
                      child: InputDecorator(
                        isEmpty: false,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.schedule, size: 20),
                          suffixIcon: const Icon(Icons.edit_outlined, size: 18),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            departureTimeLabel,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: _gap),
                  FilledButton.icon(
                    onPressed: canSearch ? onSearch : null,
                    icon: isSearching
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.search, size: 18),
                    label: Text(
                      isSearching ? 'Searching...' : 'Search',
                      maxLines: 1,
                      softWrap: false,
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      shape: pillShape,
                    ),
                  ),
                ],
              ),
            ),
            if (sameStopSelected) ...[
              const SizedBox(height: _gap),
              Text(
                'Origin and destination stops are the same.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
