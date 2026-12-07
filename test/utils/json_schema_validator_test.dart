import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/utils/json_schema_validator.dart';

void main() {
  Map<String, dynamic> schema(
    Map<String, dynamic> properties, {
    List<String> required = const [],
    bool additionalProperties = false,
  }) => {
    'type': 'object',
    'required': required,
    'additionalProperties': additionalProperties,
    'properties': properties,
  };

  test('accepts a document that satisfies the schema', () {
    final violations = validateAgainstJsonSchema(
      schema(
        {
          'name': {'type': 'string', 'minLength': 1},
          'count': {'type': 'integer', 'minimum': 0, 'maximum': 11},
        },
        required: ['name'],
      ),
      {'name': 'song', 'count': 3},
    );

    expect(violations, isEmpty);
  });

  test('reports required, unknown and mistyped properties', () {
    final violations = validateAgainstJsonSchema(
      schema(
        {
          'name': {'type': 'string'},
          'count': {'type': 'integer'},
        },
        required: ['name'],
      ),
      {'count': '3', 'extra': true},
    );

    expect(violations.map((violation) => violation.toString()).toList(), [
      'name: is required',
      'extra: is not allowed',
      'count: must be integer',
    ]);
  });

  test('checks const, enum, pattern and number bounds', () {
    final violations = validateAgainstJsonSchema(
      schema({
        'format': {'const': 'muzician-exchange'},
        'version': {'const': 1},
        'scale': {
          'enum': ['major', 'minor'],
        },
        'root': {'type': 'string', 'pattern': r'^[A-G](#|b)?$'},
        'tempo': {'type': 'number', 'exclusiveMinimum': 0, 'maximum': 400},
      }),
      {
        'format': 'other',
        'version': 2,
        'scale': 'dorian',
        'root': 'H',
        'tempo': 0,
      },
    );

    expect(violations.map((violation) => violation.path).toList(), [
      'format',
      'version',
      'scale',
      'root',
      'tempo',
    ]);
    expect(violations.first.toString(), 'format: must be "muzician-exchange"');
  });

  test('checks array items and lengths', () {
    final violations = validateAgainstJsonSchema(
      schema({
        'sections': {
          'type': 'array',
          'minItems': 1,
          'items': {
            'type': 'object',
            'required': ['bars'],
            'properties': {
              'bars': {'type': 'number', 'minimum': 0},
            },
          },
        },
      }),
      {
        'sections': [
          {'bars': 2},
          {'bars': -1},
          {'name': 'no bars'},
        ],
      },
    );

    expect(violations.map((violation) => violation.toString()).toList(), [
      'sections[1].bars: must be at least 0',
      'sections[2].bars: is required',
    ]);
  });

  test('treats a whole-number double as an integer', () {
    expect(
      validateAgainstJsonSchema(
        schema({
          'rootPc': {'type': 'integer'},
        }),
        {'rootPc': 3.0},
      ),
      isEmpty,
    );
    expect(
      validateAgainstJsonSchema(
        schema({
          'rootPc': {'type': 'integer'},
        }),
        {'rootPc': 3.5},
      ),
      hasLength(1),
    );
  });

  test('accepts null for a nullable type', () {
    expect(
      validateAgainstJsonSchema(
        schema({
          'key': {
            'type': ['object', 'null'],
          },
        }),
        {'key': null},
      ),
      isEmpty,
    );
  });
}
