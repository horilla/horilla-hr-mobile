import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/attachment.dart';
import '../../../core/api/paging.dart';
import '../../../core/auth/session.dart';
import 'ticket_models.dart';

class HelpdeskApi {
  HelpdeskApi(this._dio);

  final Dio _dio;

  /// The tickets the server lets this person see: their own, plus whatever
  /// their role covers.
  Future<List<Ticket>> fetchTickets() async {
    final rows = await fetchPages(_dio, '/helpdesk/ticket/', maxPages: 5);
    return rows.map(Ticket.fromJson).whereType<Ticket>().toList();
  }

  Future<Ticket> fetchTicket(int id) async {
    try {
      final response = await _dio.get<dynamic>('/helpdesk/ticket/$id/');
      return Ticket.fromJson(response.data) ?? (throw const ApiUnknown());
    } on DioException catch (e) {
      throw _failure(e);
    }
  }

  /// Oldest first, so the thread reads top to bottom.
  Future<List<TicketComment>> fetchComments(int ticketId) async {
    final rows = await fetchPages(_dio, '/helpdesk/ticket/$ticketId/comment/');
    final comments = rows
        .map(TicketComment.fromJson)
        .whereType<TicketComment>()
        .toList();
    comments.sort((a, b) => a.id.compareTo(b.id));
    return comments;
  }

  /// Sends the reply, then its files. Returns how many files did not go.
  Future<int> addComment(
    int ticketId,
    String text, {
    List<PickedAttachment> files = const [],
  }) async {
    final TicketComment comment;
    try {
      final response = await _dio.post<dynamic>(
        '/helpdesk/ticket/$ticketId/comment/',
        data: {'comment': text},
      );
      comment =
          TicketComment.fromJson(response.data) ?? (throw const ApiUnknown());
    } on DioException catch (e) {
      throw _failure(e);
    }
    return _upload('/helpdesk/comment/${comment.id}/attachment/', files);
  }

  /// Uploads each file; one that fails does not stop the others.
  Future<int> _upload(String path, List<PickedAttachment> files) async {
    var failed = 0;
    for (final file in files) {
      try {
        await _dio.post<dynamic>(
          path,
          data: FormData.fromMap({'file': file.toMultipart()}),
        );
      } on DioException {
        failed++;
      }
    }
    return failed;
  }

  /// Moves the ticket to [status] (resolve or close from the app) and returns
  /// it as the server now has it.
  Future<Ticket> changeStatus(int id, TicketStatus status) async {
    try {
      final response = await _dio.put<dynamic>(
        '/helpdesk/ticket/$id/status/',
        data: {'status': status.wire},
      );
      return Ticket.fromJson(response.data) ?? (throw const ApiUnknown());
    } on DioException catch (e) {
      throw _failure(e);
    }
  }

  Future<TicketOptions> fetchOptions() async {
    try {
      final response = await _dio.get<dynamic>('/helpdesk/ticket-options/');
      return TicketOptions.fromJson(response.data);
    } on DioException catch (e) {
      throw _failure(e);
    }
  }

  /// Raises the ticket, then attaches the files. [failedFiles] counts the
  /// ones that did not upload; the ticket exists either way.
  Future<({Ticket ticket, int failedFiles})> createTicket(
    TicketDraft draft, {
    List<PickedAttachment> files = const [],
  }) async {
    final Ticket ticket;
    try {
      final response = await _dio.post<dynamic>(
        '/helpdesk/ticket/',
        data: draft.toJson(),
      );
      ticket = Ticket.fromJson(response.data) ?? (throw const ApiUnknown());
    } on DioException catch (e) {
      throw _failure(e);
    }
    final failed = await _upload(
      '/helpdesk/ticket/${ticket.id}/attachment/',
      files,
    );
    return (ticket: ticket, failedFiles: failed);
  }

  ApiFailure _failure(DioException e) {
    final failure = e.error;
    return failure is ApiFailure ? failure : const ApiUnknown();
  }
}

final helpdeskApiProvider = Provider<HelpdeskApi>(
  (ref) => HelpdeskApi(ref.watch(apiClientProvider).dio),
);

final ticketsProvider = FutureProvider<List<Ticket>>(
  (ref) => ref.watch(helpdeskApiProvider).fetchTickets(),
);

final ticketProvider = FutureProvider.family<Ticket, int>(
  (ref, id) => ref.watch(helpdeskApiProvider).fetchTicket(id),
);

final ticketCommentsProvider = FutureProvider.family<List<TicketComment>, int>(
  (ref, id) => ref.watch(helpdeskApiProvider).fetchComments(id),
);

final ticketOptionsProvider = FutureProvider<TicketOptions>(
  (ref) => ref.watch(helpdeskApiProvider).fetchOptions(),
);
