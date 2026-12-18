/// Helpdesk tickets as the app shows them.
library;

import '../../../shared/widgets/app_primitives.dart';

/// Ticket states, in the order the server lists them.
enum TicketStatus {
  newTicket('new', 'New', StatusTone.info),
  inProgress('in_progress', 'In Progress', StatusTone.brand),
  onHold('on_hold', 'On Hold', StatusTone.warning),
  resolved('resolved', 'Resolved', StatusTone.success),
  canceled('canceled', 'Canceled', StatusTone.neutral);

  const TicketStatus(this.wire, this.label, this.tone);

  final String wire;
  final String label;
  final StatusTone tone;

  /// Resolved and canceled tickets need nothing more from anyone.
  bool get isClosed => this == resolved || this == canceled;

  static TicketStatus fromWire(Object? value) => TicketStatus.values.firstWhere(
    (s) => s.wire == value,
    orElse: () => TicketStatus.newTicket,
  );
}

enum TicketPriority {
  low('low', 'Low', StatusTone.neutral),
  medium('medium', 'Medium', StatusTone.warning),
  high('high', 'High', StatusTone.danger);

  const TicketPriority(this.wire, this.label, this.tone);

  final String wire;
  final String label;
  final StatusTone tone;

  static TicketPriority fromWire(Object? value) => TicketPriority.values
      .firstWhere((p) => p.wire == value, orElse: () => TicketPriority.low);
}

String? _name(Object? value) {
  if (value is! Map) return null;
  final full = value['get_full_name'];
  if (full is String && full.trim().isNotEmpty) return full.trim();
  final first = value['employee_first_name'] ?? '';
  final last = value['employee_last_name'] ?? '';
  final joined = '$first $last'.trim();
  return joined.isEmpty ? null : joined;
}

/// A file on a ticket or a reply.
class TicketAttachment {
  const TicketAttachment({
    required this.name,
    required this.url,
    required this.isImage,
  });

  final String name;

  /// As the server sends it: a path under /media/, which needs the session.
  final String url;
  final bool isImage;

  static TicketAttachment? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final url = json['file'];
    if (url is! String || url.isEmpty) return null;
    // The server stores a unique suffix before the extension; the name is
    // what people recognise their file by.
    final raw = Uri.decodeComponent(url.split('/').last);
    return TicketAttachment(
      name: raw,
      url: url,
      isImage: json['format'] == 'image',
    );
  }

  /// [url] made absolute against the signed-in host.
  String resolve(String host) => url.startsWith('http') ? url : '$host$url';
}

List<TicketAttachment> _attachments(Object? value) => [
  if (value is List)
    for (final row in value) ?TicketAttachment.fromJson(row),
];

class Ticket {
  const Ticket({
    required this.id,
    required this.title,
    required this.description,
    required this.status,
    required this.priority,
    required this.code,
    this.typeTitle,
    this.ownerId,
    this.ownerName,
    this.raisedOn,
    this.assignedTo = const [],
    this.attachments = const [],
    this.allowedStatuses = const [],
    this.createdDate,
    this.resolvedDate,
    this.deadline,
  });

  final int id;
  final String title;
  final String description;
  final TicketStatus status;
  final TicketPriority priority;

  /// What people quote: the type's prefix and the id, e.g. `LAP-007`.
  final String code;
  final String? typeTitle;
  final int? ownerId;
  final String? ownerName;

  /// Who the ticket was forwarded to: a department or a job position.
  final String? raisedOn;
  final List<String> assignedTo;
  final List<TicketAttachment> attachments;

  /// What this person may move the ticket to, as the server says; empty when
  /// they may not change it. The app offers Resolve and Close from this.
  final List<TicketStatus> allowedStatuses;
  final DateTime? createdDate;
  final DateTime? resolvedDate;
  final DateTime? deadline;

  static Ticket? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    final title = json['title'];
    if (id is! int || title is! String) return null;
    final type = json['ticket_type'];
    final prefix = type is Map ? type['prefix'] : null;
    final owner = json['employee_id'];
    final raisedOn = json['raised_on_display'];
    return Ticket(
      id: id,
      title: title,
      description: json['description'] as String? ?? '',
      status: TicketStatus.fromWire(json['status']),
      priority: TicketPriority.fromWire(json['priority']),
      code: prefix is String && prefix.isNotEmpty
          ? '$prefix-${id.toString().padLeft(3, '0')}'
          : '#$id',
      typeTitle: type is Map ? type['title'] as String? : null,
      ownerId: owner is Map ? owner['id'] as int? : null,
      ownerName: _name(owner),
      raisedOn: raisedOn is String && raisedOn.isNotEmpty ? raisedOn : null,
      assignedTo: [
        if (json['assigned_to'] is List)
          for (final person in json['assigned_to'] as List) ?_name(person),
      ],
      attachments: _attachments(json['attachments']),
      allowedStatuses: [
        if (json['allowed_statuses'] is List)
          for (final wire in json['allowed_statuses'] as List)
            TicketStatus.fromWire(wire),
      ],
      createdDate: _date(json['created_date']),
      resolvedDate: _date(json['resolved_date']),
      deadline: _date(json['deadline']),
    );
  }
}

class TicketComment {
  const TicketComment({
    required this.id,
    required this.text,
    this.authorId,
    this.authorName,
    this.date,
    this.attachments = const [],
  });

  final int id;
  final String text;
  final int? authorId;
  final String? authorName;
  final DateTime? date;
  final List<TicketAttachment> attachments;

  static TicketComment? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    if (id is! int) return null;
    final author = json['employee_id'];
    return TicketComment(
      id: id,
      text: json['comment'] as String? ?? '',
      authorId: author is Map ? author['id'] as int? : null,
      authorName: _name(author),
      date: DateTime.tryParse('${json['date']}')?.toLocal(),
      attachments: _attachments(json['attachments']),
    );
  }
}

class NamedOption {
  const NamedOption(this.id, this.name);

  final int id;
  final String name;

  static NamedOption? fromJson(Object? json, String nameKey) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json[nameKey];
    return id is int && name is String ? NamedOption(id, name) : null;
  }
}

/// What the raise-a-ticket form can offer.
class TicketOptions {
  const TicketOptions({
    required this.types,
    required this.departments,
    required this.jobPositions,
  });

  final List<NamedOption> types;
  final List<NamedOption> departments;
  final List<NamedOption> jobPositions;

  static TicketOptions fromJson(Object? json) {
    final body = json is Map<String, dynamic> ? json : const {};
    List<NamedOption> read(String key, String nameKey) => [
      if (body[key] is List)
        for (final row in body[key] as List)
          ?NamedOption.fromJson(row, nameKey),
    ];
    return TicketOptions(
      types: read('ticket_types', 'title'),
      departments: read('departments', 'name'),
      jobPositions: read('job_positions', 'name'),
    );
  }
}

/// Where a new ticket goes.
enum ForwardTo {
  department('department', 'Department'),
  jobPosition('job_position', 'Job Position');

  const ForwardTo(this.wire, this.label);

  final String wire;
  final String label;
}

class TicketDraft {
  const TicketDraft({
    required this.title,
    required this.description,
    required this.typeId,
    required this.priority,
    required this.forwardTo,
    required this.targetId,
  });

  final String title;
  final String description;
  final int typeId;
  final TicketPriority priority;
  final ForwardTo forwardTo;
  final int targetId;

  Map<String, dynamic> toJson() => {
    'title': title,
    'description': description,
    'ticket_type_id': typeId,
    'priority': priority.wire,
    'assigning_type': forwardTo.wire,
    'raised_on': '$targetId',
  };
}

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
