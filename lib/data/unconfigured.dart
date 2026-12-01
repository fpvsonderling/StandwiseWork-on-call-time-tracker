import '../core/auth/google_tokens.dart';
import '../core/errors.dart';
import '../domain/models.dart';
import '../domain/projects.dart';
import '../domain/summaries.dart';
import '../domain/timer.dart';
import 'repositories/auth_repository.dart';
import 'repositories/entries_repository.dart';
import 'repositories/org_repository.dart';
import 'repositories/platform_check_repository.dart';
import 'repositories/profile_repository.dart';
import 'repositories/projects_repository.dart';

/// Used when Firebase has not been configured yet, so the app still starts
/// (and CI can build it) before `flutterfire configure` has run.
class UnconfiguredAuthRepository implements AuthRepository {
  const UnconfiguredAuthRepository();

  @override
  Stream<AuthUser?> authStateChanges() => Stream.value(null);

  @override
  AuthUser? get currentUser => null;

  @override
  Future<AuthUser> signInWithGoogle({
    required BrowserRedirectMessages messages,
  }) => Future.error(const AppException(AppErrorCode.firebaseNotConfigured));

  @override
  bool get hasBrowserSignIn => false;

  @override
  Future<AuthUser> signInWithGoogleInBrowser() =>
      Future.error(const AppException(AppErrorCode.firebaseNotConfigured));

  @override
  Future<void> signOut() async {}

  @override
  Future<String?> idToken() async => null;
}

class UnconfiguredPlatformCheckRepository implements PlatformCheckRepository {
  const UnconfiguredPlatformCheckRepository();

  static Never _fail() =>
      throw const AppException(AppErrorCode.firebaseNotConfigured);

  @override
  Future<void> writeProbe({
    required String uid,
    required int counter,
    required String platform,
  }) async => _fail();

  @override
  Future<ProbeSnapshot?> readProbe({
    required String uid,
    bool cacheOnly = false,
  }) async => _fail();

  @override
  Stream<ProbeSnapshot?> watchProbe({required String uid}) =>
      Stream.error(const AppException(AppErrorCode.firebaseNotConfigured));

  @override
  Future<void> setNetworkEnabled(bool enabled) async => _fail();

  @override
  bool get persistenceEnabled => false;
}

class UnconfiguredProfileRepository implements ProfileRepository {
  const UnconfiguredProfileRepository();

  @override
  Stream<UserProfile?> watchProfile(String uid) => Stream.value(null);

  @override
  Future<void> saveName({
    required AuthUser user,
    required String firstName,
    required String lastName,
    required bool exists,
  }) => Future.error(const AppException(AppErrorCode.firebaseNotConfigured));

  @override
  Future<void> setLastOrg({required String uid, required String orgId}) async {}
}

class UnconfiguredOrgRepository implements OrgRepository {
  const UnconfiguredOrgRepository();

  static Future<Never> _fail() =>
      Future.error(const AppException(AppErrorCode.firebaseNotConfigured));

  @override
  Stream<List<Membership>> watchMyMemberships(String uid) => Stream.value([]);

  @override
  Stream<Organization?> watchOrg(String orgId) => Stream.value(null);

  @override
  Stream<List<Membership>> watchMembers(String orgId) => Stream.value([]);

  @override
  Stream<List<Invite>> watchPendingInvites(String orgId) => Stream.value([]);

  @override
  Future<String> createOrganization({
    required String name,
    required String currency,
    required String timezone,
  }) => _fail();

  @override
  Future<String> acceptInvite(String code) => _fail();

  @override
  Future<List<MyInvite>> myInvites() async => const [];

  @override
  Future<String> acceptInviteById({
    required String orgId,
    required String inviteId,
  }) => _fail();

  @override
  Future<InviteCode> createInvite({
    required String orgId,
    required String email,
    required OrgRole role,
  }) => _fail();

  @override
  Future<InviteCode> resendInvite({
    required String orgId,
    required String inviteId,
  }) => _fail();

  @override
  Future<void> revokeInvite({
    required String orgId,
    required String inviteId,
  }) => _fail();

  @override
  Future<void> setMemberRole({
    required String orgId,
    required String uid,
    required OrgRole role,
  }) => _fail();

  @override
  Future<void> setMemberStatus({
    required String orgId,
    required String uid,
    required MemberStatus status,
  }) => _fail();

  @override
  Future<void> removeMember({required String orgId, required String uid}) =>
      _fail();

  @override
  Future<void> transferOwnership({
    required String orgId,
    required String uid,
  }) => _fail();

  @override
  Future<void> leaveOrganization(String orgId) => _fail();

  @override
  Future<void> deleteOrganization({
    required String orgId,
    required String confirmName,
  }) => _fail();

  @override
  Future<void> deleteAccount() => _fail();

  @override
  Future<void> updateOrganization({
    required String orgId,
    required String name,
    required OrgSettings settings,
  }) => _fail();

  @override
  Stream<List<AuditEntry>> watchAuditLog(String orgId, {int limit = 100}) =>
      Stream.value(const []);
}

class UnconfiguredProjectsRepository implements ProjectsRepository {
  const UnconfiguredProjectsRepository();

  static Future<Never> _fail() =>
      Future.error(const AppException(AppErrorCode.firebaseNotConfigured));

  @override
  Stream<List<Project>> watchProjects(String orgId) => Stream.value([]);

  @override
  String newProjectId(String orgId) => 'local';

  @override
  Future<void> saveProject(
    String orgId,
    Project project, {
    required bool isNew,
  }) => _fail();

  @override
  Stream<Map<String, ProjectRate>> watchRates(String orgId, String uid) =>
      Stream.value(const {});

  @override
  Future<void> saveRate(
    String orgId,
    String uid,
    ProjectRate rate, {
    RateReview? selfApproval,
  }) => _fail();

  @override
  Future<void> setMemberRate(
    String orgId,
    String uid,
    ProjectRate rate,
    RateReview review,
  ) => _fail();

  @override
  Future<void> reviewRate(
    String orgId,
    String uid,
    ProjectRate rate,
    RateReview review, {
    required bool approved,
  }) => _fail();
}

class UnconfiguredEntriesRepository implements EntriesRepository {
  const UnconfiguredEntriesRepository();

  static Future<Never> _fail() =>
      Future.error(const AppException(AppErrorCode.firebaseNotConfigured));

  @override
  Stream<RunningTimer?> watchTimer(String orgId, String uid) =>
      Stream.value(null);

  @override
  Future<void> startTimer(
    String orgId,
    String uid,
    RunningTimer timer, {
    TimeEntry? stopped,
  }) => _fail();

  @override
  Future<void> updateTimer(String orgId, String uid, RunningTimer timer) =>
      _fail();

  @override
  Future<void> stopTimer(String orgId, String uid, TimeEntry? entry) => _fail();

  @override
  String newEntryId(String orgId) => 'local';

  @override
  Future<void> addEntry(String orgId, TimeEntry entry) => _fail();

  @override
  Future<void> updateEntry(String orgId, TimeEntry entry) => _fail();

  @override
  Future<void> editEntryAsAdmin(
    String orgId,
    TimeEntry entry,
    EntryEdit edit, {
    required EntrySnapshot original,
  }) => _fail();

  @override
  Future<void> setDeletedAsAdmin(
    String orgId,
    TimeEntry entry,
    EntryEdit edit, {
    required EntrySnapshot original,
    required bool deleted,
  }) => _fail();

  @override
  Future<void> setApproval(
    String orgId,
    List<String> entryIds,
    EntryApproval? approval,
  ) => _fail();

  @override
  Future<void> setDeleted(
    String orgId,
    String entryId, {
    required bool deleted,
  }) => _fail();

  @override
  Stream<List<TimeEntry>> watchEntries(
    String orgId, {
    required String? uid,
    required DateTime from,
    DateTime? to,
    bool includeAdminDeleted = false,
  }) => Stream.value(const []);

  @override
  Stream<List<MonthSummary>> watchSummaries(
    String orgId, {
    required String? uid,
    List<String>? monthKeys,
  }) => Stream.value(const []);
}
