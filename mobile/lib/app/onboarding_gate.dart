import '../models/food_contracts.dart';

bool hasOnboardingSession(FoodRepository repo) {
  final account = repo.account;
  return repo.identityHydrated &&
      account.uid.isNotEmpty &&
      !account.isSignedOut &&
      account.isActiveSession;
}

bool needsAccountOnboarding(FoodRepository repo) =>
    hasOnboardingSession(repo) &&
    (!repo.account.isGuest || repo.account.uid == 'guest-local') &&
    !repo.isCurrentAccountOnboarded;
