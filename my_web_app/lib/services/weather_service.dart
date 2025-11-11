import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import '../models/weather_model.dart';
import '../models/forecast_model.dart';

class WeatherService {
  // Replace with your OpenWeatherMap API key
  // Get one for free at https://openweathermap.org/api
  static const String apiKey = '950a31f190adf7f454a28865b3a6a93e';
  static const String baseUrl = 'https://api.openweathermap.org/data/2.5/weather';
  static const String forecastUrl = 'https://api.openweathermap.org/data/2.5/forecast';
  static const String geocodingUrl = 'http://api.openweathermap.org/geo/1.0/direct';

  Future<Map<String, dynamic>> getCurrentWeatherWithCoords() async {
    try {
      // Get current position
      Position position = await _getCurrentPosition();
      
      // Get location name
      String locationName = await _getLocationName(
        position.latitude,
        position.longitude,
      );

      // Fetch weather data (using imperial units for Fahrenheit)
      final response = await http.get(
        Uri.parse(
          '$baseUrl?lat=${position.latitude}&lon=${position.longitude}&appid=$apiKey&units=imperial',
        ),
      );

      if (response.statusCode == 200) {
        final jsonData = json.decode(response.body);
        return {
          'weather': WeatherModel.fromJson(jsonData, locationName),
          'lat': position.latitude,
          'lon': position.longitude,
        };
      } else {
        throw Exception('Failed to load weather data: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error fetching weather: $e');
    }
  }

  Future<WeatherModel> getCurrentWeather() async {
    final result = await getCurrentWeatherWithCoords();
    return result['weather'] as WeatherModel;
  }

  Future<Map<String, dynamic>> getWeatherByCityWithCoords(String cityName) async {
    try {
      // First, get coordinates for the city
      final geoResponse = await http.get(
        Uri.parse(
          '$geocodingUrl?q=$cityName&limit=1&appid=$apiKey',
        ),
      );

      if (geoResponse.statusCode != 200) {
        throw Exception('City not found');
      }

      final geoData = json.decode(geoResponse.body) as List;
      if (geoData.isEmpty) {
        throw Exception('City not found');
      }

      final lat = geoData[0]['lat'] as num;
      final lon = geoData[0]['lon'] as num;
      final name = geoData[0]['name'] as String;
      final country = geoData[0]['country'] as String?;
      final locationName = country != null ? '$name, $country' : name;

      // Fetch weather data
      final response = await http.get(
        Uri.parse(
          '$baseUrl?lat=$lat&lon=$lon&appid=$apiKey&units=imperial',
        ),
      );

      if (response.statusCode == 200) {
        final jsonData = json.decode(response.body);
        return {
          'weather': WeatherModel.fromJson(jsonData, locationName),
          'lat': lat.toDouble(),
          'lon': lon.toDouble(),
        };
      } else {
        throw Exception('Failed to load weather data: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error fetching weather: $e');
    }
  }

  Future<WeatherModel> getWeatherByCity(String cityName) async {
    final result = await getWeatherByCityWithCoords(cityName);
    return result['weather'] as WeatherModel;
  }

  Future<List<ForecastModel>> getForecast(double lat, double lon) async {
    try {
      final response = await http.get(
        Uri.parse(
          '$forecastUrl?lat=$lat&lon=$lon&appid=$apiKey&units=imperial',
        ),
      );

      if (response.statusCode == 200) {
        final jsonData = json.decode(response.body);
        final List<dynamic> list = jsonData['list'] as List;
        
        // Group by day and get daily forecasts
        Map<String, List<dynamic>> dailyData = {};
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        
        for (var item in list) {
          final date = DateTime.fromMillisecondsSinceEpoch(item['dt'] * 1000);
          final itemDate = DateTime(date.year, date.month, date.day);
          
          // Skip today, start from tomorrow
          final tomorrow = today.add(const Duration(days: 1));
          if (itemDate.isBefore(tomorrow)) {
            continue;
          }
          
          final dayKey = '${itemDate.year}-${itemDate.month}-${itemDate.day}';
          if (!dailyData.containsKey(dayKey)) {
            dailyData[dayKey] = [];
          }
          dailyData[dayKey]!.add(item);
        }

        // Convert to daily forecasts (max 7 days)
        List<ForecastModel> forecasts = [];
        final sortedDays = dailyData.keys.toList()..sort();
        
        for (var dayKey in sortedDays.take(7)) {
          final dayItems = dailyData[dayKey]!;
          
          // Calculate max and min from all items in the day
          double maxTemp = double.negativeInfinity;
          double minTemp = double.infinity;
          
          for (var item in dayItems) {
            final temp = (item['main']['temp'] as num).toDouble();
            if (temp > maxTemp) maxTemp = temp;
            if (temp < minTemp) minTemp = temp;
          }
          
          // Use the middle of the day forecast (around noon) for icon/description
          final midIndex = dayItems.length ~/ 2;
          final midDayItem = dayItems[midIndex.clamp(0, dayItems.length - 1)];

          forecasts.add(ForecastModel(
            date: DateTime.fromMillisecondsSinceEpoch(midDayItem['dt'] * 1000),
            maxTemp: maxTemp,
            minTemp: minTemp,
            description: midDayItem['weather'][0]['description'] as String,
            icon: midDayItem['weather'][0]['icon'] as String,
            windSpeed: (midDayItem['wind']['speed'] as num?)?.toDouble() ?? 0.0,
            humidity: midDayItem['main']['humidity'] as int? ?? 0,
          ));
        }

        return forecasts;
      } else {
        throw Exception('Failed to load forecast: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error fetching forecast: $e');
    }
  }

  Future<List<Map<String, dynamic>>> searchCities(String query) async {
    try {
      final response = await http.get(
        Uri.parse(
          '$geocodingUrl?q=$query&limit=5&appid=$apiKey',
        ),
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data.map((item) => {
          'name': item['name'] as String,
          'country': item['country'] as String? ?? '',
          'state': item['state'] as String? ?? '',
          'lat': item['lat'] as num,
          'lon': item['lon'] as num,
        }).toList();
      } else {
        return [];
      }
    } catch (e) {
      return [];
    }
  }

  Future<Position> _getCurrentPosition() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Location services are disabled.');
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception('Location permissions are denied');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception(
        'Location permissions are permanently denied, we cannot request permissions.',
      );
    }

    return await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
  }

  Future<String> _getLocationName(double lat, double lon) async {
    try {
      // Try using OpenWeatherMap reverse geocoding first for better city names
      final response = await http.get(
        Uri.parse(
          'http://api.openweathermap.org/geo/1.0/reverse?lat=$lat&lon=$lon&limit=1&appid=$apiKey',
        ),
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        if (data.isNotEmpty) {
          final name = data[0]['name'] as String? ?? '';
          final country = data[0]['country'] as String? ?? '';
          if (name.isNotEmpty && country.isNotEmpty) {
            return '$name, $country';
          } else if (name.isNotEmpty) {
            return name;
          }
        }
      }

      // Fallback to geocoding package
      List<Placemark> placemarks = await placemarkFromCoordinates(lat, lon);
      if (placemarks.isNotEmpty) {
        Placemark place = placemarks[0];
        String city = place.locality ?? place.subAdministrativeArea ?? place.administrativeArea ?? '';
        String country = place.country ?? '';
        
        if (city.isNotEmpty && country.isNotEmpty) {
          return '$city, $country';
        } else if (city.isNotEmpty) {
          return city;
        }
      }
      
      // Last resort - return coordinates (shouldn't happen often)
      return 'Unknown Location';
    } catch (e) {
      return 'Unknown Location';
    }
  }
}

