import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:drift/drift.dart';

/// Serializable query descriptor for Attachment queries.
class AttachmentQueryDescriptor {
  final List<AttachmentQueryCondition> conditions;
  final AttachmentQueryLogic logic;

  AttachmentQueryDescriptor({required this.conditions, this.logic = AttachmentQueryLogic.and});

  /// Build a Drift SQL [Expression] from this descriptor.
  Expression<bool>? buildExpression($AttachmentsTableTable t) {
    if (conditions.isEmpty) return null;

    Expression<bool> result = conditions.first.buildExpression(t);
    for (int i = 1; i < conditions.length; i++) {
      final expr = conditions[i].buildExpression(t);
      result = logic == AttachmentQueryLogic.and ? (result & expr) : (result | expr);
    }
    return result;
  }

  /// Convert to a serializable map
  Map<String, dynamic> toMap() {
    return {'conditions': conditions.map((c) => c.toMap()).toList(), 'logic': logic.name};
  }

  /// Create from a serialized map
  factory AttachmentQueryDescriptor.fromMap(Map<String, dynamic> map) {
    return AttachmentQueryDescriptor(
      conditions: (map['conditions'] as List).map((c) => AttachmentQueryCondition.fromMap(c)).toList(),
      logic: AttachmentQueryLogic.values.firstWhere(
        (e) => e.name == map['logic'],
        orElse: () => AttachmentQueryLogic.and,
      ),
    );
  }
}

enum AttachmentQueryLogic { and, or }

/// Individual query condition for attachment fields
class AttachmentQueryCondition {
  final AttachmentQueryField field;
  final AttachmentQueryOperator operator;
  final dynamic value;

  AttachmentQueryCondition({required this.field, required this.operator, required this.value});

  /// Build a Drift SQL [Expression] from this condition.
  Expression<bool> buildExpression($AttachmentsTableTable t) {
    switch (field) {
      case AttachmentQueryField.id:
        return _buildIntExpression(t.id, value);
      case AttachmentQueryField.originalROWID:
        return _buildIntExpression(t.originalRowid, value);
      case AttachmentQueryField.guid:
        return _buildStringExpression(t.guid, value);
      case AttachmentQueryField.uti:
        return _buildStringExpression(t.uti, value);
      case AttachmentQueryField.mimeType:
        return _buildStringExpression(t.mimeType, value);
      case AttachmentQueryField.isOutgoing:
        return _buildBoolExpression(t.isOutgoing, value);
      case AttachmentQueryField.transferName:
        return _buildStringExpression(t.transferName, value);
      case AttachmentQueryField.totalBytes:
        return _buildIntExpression(t.totalBytes, value);
      case AttachmentQueryField.height:
        return _buildIntExpression(t.height, value);
      case AttachmentQueryField.width:
        return _buildIntExpression(t.width, value);
      case AttachmentQueryField.hasLivePhoto:
        return _buildBoolExpression(t.hasLivePhoto, value);
    }
  }

  Expression<bool> _buildIntExpression(GeneratedColumn<int> column, dynamic value) {
    switch (operator) {
      case AttachmentQueryOperator.equals:
        return column.equals(value as int);
      case AttachmentQueryOperator.notEquals:
        return column.isNotValue(value as int);
      case AttachmentQueryOperator.greaterThan:
        return column.isBiggerThanValue(value as int);
      case AttachmentQueryOperator.lessThan:
        return column.isSmallerThanValue(value as int);
      case AttachmentQueryOperator.greaterOrEqual:
        return column.isBiggerOrEqualValue(value as int);
      case AttachmentQueryOperator.lessOrEqual:
        return column.isSmallerOrEqualValue(value as int);
      case AttachmentQueryOperator.between:
        final values = value as List;
        return column.isBetweenValues(values[0] as int, values[1] as int);
      case AttachmentQueryOperator.oneOf:
        return column.isIn(List<int>.from(value as List));
      case AttachmentQueryOperator.notOneOf:
        return column.isNotIn(List<int>.from(value as List));
      default:
        throw UnsupportedError('Operator ${operator.name} not supported for int fields');
    }
  }

  Expression<bool> _buildStringExpression(GeneratedColumn<String> column, dynamic value) {
    final lowered = column.lower();
    switch (operator) {
      case AttachmentQueryOperator.equals:
        return lowered.equals((value as String).toLowerCase());
      case AttachmentQueryOperator.notEquals:
        return lowered.equals((value as String).toLowerCase()).not();
      case AttachmentQueryOperator.contains:
        return lowered.like('%${_escapeLike((value as String).toLowerCase())}%');
      case AttachmentQueryOperator.startsWith:
        return lowered.like('${_escapeLike((value as String).toLowerCase())}%');
      case AttachmentQueryOperator.endsWith:
        return lowered.like('%${_escapeLike((value as String).toLowerCase())}');
      case AttachmentQueryOperator.oneOf:
        final loweredValues = List<String>.from(value as List).map((e) => e.toLowerCase()).toList();
        return lowered.isIn(loweredValues);
      default:
        throw UnsupportedError('Operator ${operator.name} not supported for string fields');
    }
  }

  Expression<bool> _buildBoolExpression(GeneratedColumn<bool> column, dynamic value) {
    switch (operator) {
      case AttachmentQueryOperator.equals:
        return column.equals(value as bool);
      case AttachmentQueryOperator.notEquals:
        return column.isNotValue(value as bool);
      default:
        throw UnsupportedError('Operator ${operator.name} not supported for bool fields');
    }
  }

  static String _escapeLike(String input) => input.replaceAll('%', r'\%').replaceAll('_', r'\_');

  Map<String, dynamic> toMap() {
    return {'field': field.name, 'operator': operator.name, 'value': value};
  }

  factory AttachmentQueryCondition.fromMap(Map<String, dynamic> map) {
    return AttachmentQueryCondition(
      field: AttachmentQueryField.values.firstWhere((e) => e.name == map['field']),
      operator: AttachmentQueryOperator.values.firstWhere((e) => e.name == map['operator']),
      value: map['value'],
    );
  }
}

enum AttachmentQueryField {
  id,
  originalROWID,
  guid,
  uti,
  mimeType,
  isOutgoing,
  transferName,
  totalBytes,
  height,
  width,
  hasLivePhoto,
}

enum AttachmentQueryOperator {
  equals,
  notEquals,
  greaterThan,
  lessThan,
  greaterOrEqual,
  lessOrEqual,
  between,
  contains,
  startsWith,
  endsWith,
  oneOf,
  notOneOf,
}
