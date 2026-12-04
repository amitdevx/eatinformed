# Mobile compatibility tests

`tool/supported-tests.txt` lists the EatInformed food scanning, account, onboarding, and startup flows that gate pull requests.

Other test files cover inherited GymMane fitness screens and utilities that are not part of the documented Android food-scanning product. They remain in the repository and run in the scheduled compatibility workflow; they are not silently deleted or counted as supported EatInformed coverage. The full suite currently has legacy failures, which the scheduled workflow reports separately.
