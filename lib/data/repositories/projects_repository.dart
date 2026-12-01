import '../../domain/projects.dart';

/// Projects and the signed-in member's own rates (spec §5.2, §5.4). Plain
/// Firestore writes protected by rules, so they work offline: methods return
/// once the local cache has the change.
abstract interface class ProjectsRepository {
  /// All projects of the organization, including archived and deleted ones
  /// (entries still name them).
  Stream<List<Project>> watchProjects(String orgId);

  /// A new client-generated project ID.
  String newProjectId(String orgId);

  /// Admins only. [isNew] creates the document.
  Future<void> saveProject(
    String orgId,
    Project project, {
    required bool isNew,
  });

  /// The member's own rates keyed by project ID (or [noProjectKey]).
  Stream<Map<String, ProjectRate>> watchRates(String orgId, String uid);

  /// The member saves their own [rate]: it waits for approval, unless
  /// [selfApproval] is set (an admin's own rate).
  Future<void> saveRate(
    String orgId,
    String uid,
    ProjectRate rate, {
    RateReview? selfApproval,
  });

  /// An admin sets member [uid]'s [rate]; it is saved approved, signed
  /// with [review] (D-055).
  Future<void> setMemberRate(
    String orgId,
    String uid,
    ProjectRate rate,
    RateReview review,
  );

  /// An admin approves or rejects member [uid]'s [rate] as they saw it; the
  /// write fails if the member changed it in the meantime (rules).
  Future<void> reviewRate(
    String orgId,
    String uid,
    ProjectRate rate,
    RateReview review, {
    required bool approved,
  });
}
