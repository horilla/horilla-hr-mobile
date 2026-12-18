import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/helpdesk/data/ticket_models.dart';

void main() {
  const row = {
    'id': 7,
    'title': 'Screen flickers',
    'description': 'It flickers when charging.',
    'status': 'in_progress',
    'priority': 'high',
    'created_date': '2026-12-10',
    'employee_id': {'id': 3, 'get_full_name': 'Asha Nair'},
    'ticket_type': {'id': 1, 'title': 'Laptop Issue', 'prefix': 'LAP'},
    'raised_on_display': 'IT Support',
    'assigned_to': [
      {'id': 9, 'get_full_name': 'Ravi Menon'},
    ],
  };

  test('reads a ticket row the way the server writes it', () {
    final ticket = Ticket.fromJson(row)!;
    expect(ticket.code, 'LAP-007');
    expect(ticket.status, TicketStatus.inProgress);
    expect(ticket.status.isClosed, isFalse);
    expect(ticket.priority, TicketPriority.high);
    expect(ticket.ownerName, 'Asha Nair');
    expect(ticket.raisedOn, 'IT Support');
    expect(ticket.assignedTo, ['Ravi Menon']);
    expect(ticket.createdDate, DateTime(2026, 12, 10));
  });

  test('falls back to the id when there is no prefix, and to new status', () {
    final ticket = Ticket.fromJson({'id': 4, 'title': 'Hi', 'status': '???'})!;
    expect(ticket.code, '#4');
    expect(ticket.status, TicketStatus.newTicket);
  });

  test('what this person may do with the ticket comes from the server', () {
    final ticket = Ticket.fromJson({
      'id': 5,
      'title': 'Hi',
      'allowed_statuses': ['resolved', 'canceled'],
    })!;
    expect(ticket.allowedStatuses, [
      TicketStatus.resolved,
      TicketStatus.canceled,
    ]);
    expect(Ticket.fromJson({'id': 6, 'title': 'Hi'})!.allowedStatuses, isEmpty);
  });

  test('a row without an id or title is dropped', () {
    expect(Ticket.fromJson({'title': 'No id'}), isNull);
    expect(Ticket.fromJson('nope'), isNull);
  });

  test('resolved and canceled count as closed', () {
    expect(TicketStatus.resolved.isClosed, isTrue);
    expect(TicketStatus.canceled.isClosed, isTrue);
    expect(TicketStatus.onHold.isClosed, isFalse);
  });

  test('a draft is written the way the ticket endpoint wants it', () {
    const draft = TicketDraft(
      title: 'T',
      description: 'D',
      typeId: 2,
      priority: TicketPriority.medium,
      forwardTo: ForwardTo.jobPosition,
      targetId: 5,
    );
    expect(draft.toJson(), {
      'title': 'T',
      'description': 'D',
      'ticket_type_id': 2,
      'priority': 'medium',
      'assigning_type': 'job_position',
      'raised_on': '5',
    });
  });

  test('comments carry their author and sort by id elsewhere', () {
    final comment = TicketComment.fromJson({
      'id': 2,
      'comment': 'Any update?',
      'employee_id': {'id': 3, 'get_full_name': 'Asha Nair'},
      'date': '2026-12-11T09:30:00Z',
    })!;
    expect(comment.authorId, 3);
    expect(comment.text, 'Any update?');
    expect(comment.date, isNotNull);
  });

  test('form options are read from the options endpoint', () {
    final options = TicketOptions.fromJson({
      'ticket_types': [
        {'id': 1, 'title': 'Laptop Issue'},
      ],
      'departments': [
        {'id': 2, 'name': 'IT Support'},
      ],
      'job_positions': const [],
    });
    expect(options.types.single.name, 'Laptop Issue');
    expect(options.departments.single.id, 2);
    expect(options.jobPositions, isEmpty);
  });
}
