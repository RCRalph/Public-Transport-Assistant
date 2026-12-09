class MinHeap<T extends Comparable<T>> {
  final List<T> _items = [];

  bool get isEmpty => _items.isEmpty;
  int get length => _items.length;

  void push(T value) {
    _items.add(value);
    _siftUp(_items.length - 1);
  }

  T pop() {
    final top = _items.first;
    final last = _items.removeLast();
    if (_items.isNotEmpty) {
      _items[0] = last;
      _siftDown(0);
    }
    return top;
  }

  void _siftUp(int index) {
    while (index > 0) {
      final parent = (index - 1) >> 1;
      if (_items[index].compareTo(_items[parent]) >= 0) break;
      final tmp = _items[index];
      _items[index] = _items[parent];
      _items[parent] = tmp;
      index = parent;
    }
  }

  void _siftDown(int index) {
    final len = _items.length;
    while (true) {
      final left = (index << 1) + 1;
      final right = left + 1;
      var smallest = index;

      if (left < len && _items[left].compareTo(_items[smallest]) < 0) {
        smallest = left;
      }
      if (right < len && _items[right].compareTo(_items[smallest]) < 0) {
        smallest = right;
      }
      if (smallest == index) break;

      final tmp = _items[index];
      _items[index] = _items[smallest];
      _items[smallest] = tmp;
      index = smallest;
    }
  }
}
