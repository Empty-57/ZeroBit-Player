import 'package:flutter_test/flutter_test.dart';
import 'package:zerobit_player/core/utils/format_time.dart';

void main() {
  group('formatTime', () {
    test('格式化 0 秒、小于一分钟、整分钟和超过一小时', () {
      expect(formatTime(totalSeconds: 0), '00:00');
      expect(formatTime(totalSeconds: 9.9), '00:09');
      expect(formatTime(totalSeconds: 60), '01:00');
      expect(formatTime(totalSeconds: 125.4), '02:05');
      expect(formatTime(totalSeconds: 3661), '61:01');
    });
  });

  group('formatTimeDHMS', () {
    test('处理非正值、秒、分、时与天边界', () {
      expect(formatTimeDHMS(0), '0 M');
      expect(formatTimeDHMS(-10), '0 M');
      expect(formatTimeDHMS(5), '05s');
      expect(formatTimeDHMS(65), '1M 05s');
      expect(formatTimeDHMS(3600), '1H 0M 00s');
      expect(formatTimeDHMS(90061), '1 D 1H 1M 01s');
    });
  });
}
