/// Combines lines that are part of the same log message. Lines go in through [add]; finished entries come out of
/// [take]. [close] finishes the entry in progress.
class LogEntryJoiner implements Sink<String> {
  static final _dateStart = RegExp(r'^\d{4}-\d{2}-\d{2}');
  static final _ansiEscape = RegExp(r'\x1B\[[0-?]*[ -/]*[@-~]');

  final StringBuffer _current = StringBuffer();
  List<String> _entries = [];

  /// The entries finished since the last call.
  List<String> take() {
    final entries = _entries;
    _entries = [];
    return entries;
  }

  @override
  void add(String rawLine) {
    // PrettyPrinter wraps ERROR/TRACE/FATAL entries in Unicode box borders:
    //   ┌──...  (top border — skip)
    //   │ 2024-...  (content with │ prefix — strip prefix)
    //   └──...  (bottom border — skip)
    // Stripping these allows the date-start check below to work for all levels.
    String line = rawLine.replaceAll(_ansiEscape, '');

    // Skip horizontal box border lines (┌, └, ├).
    if (line.startsWith('┌') || line.startsWith('└') || line.startsWith('├')) return;
    // Strip the vertical-bar prefix used by boxed content lines.
    if (line.startsWith('│ ')) line = line.substring(2);

    if (_dateStart.hasMatch(line)) {
      close();
      _current.write(line);
    } else if (_current.isNotEmpty) {
      _current.write('\n$line');
    }
  }

  @override
  void close() {
    if (_current.isEmpty) return;
    _entries.add(_current.toString());
    _current.clear();
  }
}

/// The timestamp an entry starts with, or year 0 if it doesn't parse, so such entries sort first.
DateTime parseLogEntryTime(String entry) {
  final space = entry.indexOf(' ');
  return DateTime.tryParse(space < 0 ? entry : entry.substring(0, space)) ?? DateTime(0);
}
