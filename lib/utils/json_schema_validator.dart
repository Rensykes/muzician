/// Minimal JSON Schema validation for bundled schemas.
///
/// Supports the keyword subset used by `schemas/muzician-exchange.v1.schema.json`:
/// `type`, `const`, `enum`, `required`, `properties`, `additionalProperties`
/// (only `false`), `items`, `minItems`, `maxItems`, `minimum`, `maximum`,
/// `exclusiveMinimum`, `minLength` and `pattern`. Annotations (`$schema`,
/// `$id`, `title`, `description`) and unknown keywords are ignored, so a
/// schema using them still validates the parts this validator understands.
library;

/// One schema violation, addressed by its JSON path.
class JsonSchemaViolation {
  const JsonSchemaViolation({required this.path, required this.message});

  /// JSON path of the offending value, e.g. `sections[0].chords[1].symbol`.
  /// Empty for the document root.
  final String path;

  final String message;

  @override
  String toString() => path.isEmpty ? message : '$path: $message';
}

/// Returns every violation of [schema] found in [instance], in document order.
/// An empty list means [instance] validates.
List<JsonSchemaViolation> validateAgainstJsonSchema(
  Map<String, dynamic> schema,
  Object? instance,
) {
  final violations = <JsonSchemaViolation>[];
  _validate(schema, instance, '', violations);
  return violations;
}

void _validate(
  Map<String, dynamic> schema,
  Object? instance,
  String path,
  List<JsonSchemaViolation> out,
) {
  final type = schema['type'];
  if (type != null && !_matchesType(type, instance)) {
    out.add(
      JsonSchemaViolation(
        path: path,
        message: 'must be ${_describeType(type)}',
      ),
    );
    return;
  }

  if (schema.containsKey('const') && !_jsonEquals(schema['const'], instance)) {
    out.add(
      JsonSchemaViolation(
        path: path,
        message: 'must be ${_encode(schema['const'])}',
      ),
    );
  }

  final enumValues = schema['enum'];
  if (enumValues is List &&
      !enumValues.any((value) => _jsonEquals(value, instance))) {
    out.add(
      JsonSchemaViolation(
        path: path,
        message: 'must be one of ${enumValues.map(_encode).join(', ')}',
      ),
    );
  }

  if (instance is String) {
    final minLength = schema['minLength'];
    if (minLength is int && instance.length < minLength) {
      out.add(
        JsonSchemaViolation(
          path: path,
          message: 'must be at least $minLength characters long',
        ),
      );
    }
    final pattern = schema['pattern'];
    if (pattern is String && !RegExp(pattern).hasMatch(instance)) {
      out.add(JsonSchemaViolation(path: path, message: 'must match $pattern'));
    }
  }

  if (instance is num) {
    final minimum = schema['minimum'];
    if (minimum is num && instance < minimum) {
      out.add(
        JsonSchemaViolation(path: path, message: 'must be at least $minimum'),
      );
    }
    final maximum = schema['maximum'];
    if (maximum is num && instance > maximum) {
      out.add(
        JsonSchemaViolation(path: path, message: 'must be at most $maximum'),
      );
    }
    final exclusiveMinimum = schema['exclusiveMinimum'];
    if (exclusiveMinimum is num && instance <= exclusiveMinimum) {
      out.add(
        JsonSchemaViolation(
          path: path,
          message: 'must be greater than $exclusiveMinimum',
        ),
      );
    }
  }

  if (instance is List) {
    final minItems = schema['minItems'];
    if (minItems is int && instance.length < minItems) {
      out.add(
        JsonSchemaViolation(
          path: path,
          message: 'must have at least $minItems items',
        ),
      );
    }
    final maxItems = schema['maxItems'];
    if (maxItems is int && instance.length > maxItems) {
      out.add(
        JsonSchemaViolation(
          path: path,
          message: 'must have at most $maxItems items',
        ),
      );
    }
    final items = schema['items'];
    if (items is Map<String, dynamic>) {
      for (var i = 0; i < instance.length; i++) {
        _validate(items, instance[i], '$path[$i]', out);
      }
    }
  }

  if (instance is Map) {
    final properties = schema['properties'];
    final known = properties is Map ? properties : const {};
    final required = schema['required'];
    if (required is List) {
      for (final key in required.whereType<String>()) {
        if (!instance.containsKey(key)) {
          out.add(
            JsonSchemaViolation(
              path: _child(path, key),
              message: 'is required',
            ),
          );
        }
      }
    }
    if (schema['additionalProperties'] == false) {
      for (final key in instance.keys.whereType<String>()) {
        if (!known.containsKey(key)) {
          out.add(
            JsonSchemaViolation(
              path: _child(path, key),
              message: 'is not allowed',
            ),
          );
        }
      }
    }
    if (properties is Map) {
      for (final entry in properties.entries) {
        final key = entry.key;
        if (key is! String || !instance.containsKey(key)) continue;
        final childSchema = entry.value;
        if (childSchema is Map<String, dynamic>) {
          _validate(childSchema, instance[key], _child(path, key), out);
        }
      }
    }
  }
}

String _child(String path, String key) => path.isEmpty ? key : '$path.$key';

bool _matchesType(Object type, Object? instance) {
  bool matches(String name) => switch (name) {
    'object' => instance is Map,
    'array' => instance is List,
    'string' => instance is String,
    'number' => instance is num,
    // JSON Schema treats 4.0 as an integer; Dart decodes it as a double.
    'integer' =>
      instance is int ||
          (instance is double && instance == instance.roundToDouble()),
    'boolean' => instance is bool,
    'null' => instance == null,
    _ => true,
  };
  if (type is List) return type.whereType<String>().any(matches);
  if (type is String) return matches(type);
  return true;
}

String _describeType(Object type) =>
    type is List ? type.whereType<String>().join(' or ') : '$type';

bool _jsonEquals(Object? left, Object? right) {
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (!_jsonEquals(left[i], right[i])) return false;
    }
    return true;
  }
  if (left is Map && right is Map) {
    if (left.length != right.length) return false;
    for (final entry in left.entries) {
      if (!right.containsKey(entry.key)) return false;
      if (!_jsonEquals(entry.value, right[entry.key])) return false;
    }
    return true;
  }
  if (left is num && right is num) return left == right;
  return left == right;
}

String _encode(Object? value) => switch (value) {
  null => 'null',
  String() => '"$value"',
  _ => '$value',
};
