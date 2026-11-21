import '../models/invoice_revision.dart';

abstract interface class InvoiceRevisionRepository {
  Future<List<InvoiceRevision>> history(InvoiceRevisionTarget target);
  Future<InvoiceRevision> correctNotes(InvoiceNoteCorrection correction);
}
