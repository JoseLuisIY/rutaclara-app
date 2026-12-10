import 'dart:math';

import 'package:maplibre_gl/maplibre_gl.dart';

/// Decodifica una polilínea codificada estilo Google (el formato que usa
/// Valhalla en `trip.legs[].shape`, con precisión 6 en vez de la 5 estándar).
List<LatLng> decodePolyline(String encoded, {int precision = 6}) {
  final points = <LatLng>[];
  final factor = pow(10, precision);
  var index = 0;
  var lat = 0;
  var lng = 0;

  while (index < encoded.length) {
    lat += _decodeNextDelta(encoded, (i) => index = i, () => index);
    lng += _decodeNextDelta(encoded, (i) => index = i, () => index);
    points.add(LatLng(lat / factor, lng / factor));
  }

  return points;
}

int _decodeNextDelta(
  String encoded,
  void Function(int) setIndex,
  int Function() getIndex,
) {
  var index = getIndex();
  var result = 0;
  var shift = 0;
  int b;
  do {
    b = encoded.codeUnitAt(index++) - 63;
    result |= (b & 0x1f) << shift;
    shift += 5;
  } while (b >= 0x20);
  setIndex(index);
  return (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
}
