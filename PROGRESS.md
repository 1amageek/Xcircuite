# Progress

- [x] FX1 Repair profile stage verdict and structured failure publication `depends:none` `parallel:none`
  - [x] FX1.1 Fix contracts for phase/cause/context ownership, immutable failure artifacts and publication failure `depends:none` `parallel:none`
  - [x] FX1.2 Reproduce both violations through behavioral regression tests on actual executors `depends:FX1.1` `parallel:none`
  - [x] FX1.3 Implement consistent gates and typed failure records in both profile executors `depends:FX1.2` `parallel:none`
  - [x] FX1.4 Review the complete change and verify regression, retry, publication and serialization boundaries `depends:FX1.3` `parallel:none`
  - [x] FX1.5 Commit only the verified sprint changes on the current branch `depends:FX1.4` `parallel:none`
- [ ] FX2 Verify cumulative profile execution through the normal exact dependency graph and record the integrated evidence `depends:FX1` `parallel:none`
