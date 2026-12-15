;; Bare-bones Guix System for stealth: console only, linux-libre, no nonguix.
;; Built entirely from source: `guix system init --no-substitutes`.
(use-modules (gnu))
(use-service-modules networking ssh)

(operating-system
  (host-name "stealth")
  (timezone "America/New_York")
  (locale "en_US.utf8")
  (keyboard-layout (keyboard-layout "us"))

  (bootloader (bootloader-configuration
               (bootloader grub-efi-bootloader)
               (targets '("/boot/efi"))
               (keyboard-layout keyboard-layout)))

  ;; ext4, not btrfs: build-time tests that rescan a directory through an
  ;; open fd fail on btrfs (seen with python-filelock on beast's Nix build).
  (file-systems (cons* (file-system
                         (mount-point "/")
                         (device (file-system-label "guix-root"))
                         (type "ext4"))
                       (file-system
                         (mount-point "/boot/efi")
                         (device (file-system-label "ESP"))
                         (type "vfat"))
                       %base-file-systems))

  (users (cons (user-account
                (name "brian")
                (group "users")
                (supplementary-groups '("wheel" "netdev" "audio" "video")))
               %base-user-accounts))

  (packages %base-packages)

  (services (cons* (service dhcpcd-service-type)
                   ;; Password logins for now; switch to keys later.
                   (service openssh-service-type
                            (openssh-configuration
                             (password-authentication? #t)))
                   (modify-services %base-services
                     ;; Never fetch prebuilt binaries: build everything locally.
                     (guix-service-type config =>
                       (guix-configuration
                        (inherit config)
                        (use-substitutes? #f)
                        ;; 4 jobs x 4 cores fills stealth's 16 threads without
                        ;; oversubscribing: beast's from-source Nix build hit
                        ;; timing-test failures at its default parallelism.
                        (extra-options '("--max-jobs=4" "--cores=4"))))))))
