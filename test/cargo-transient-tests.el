;;; cargo-transient-tests.el --- Tests for cargo-transient -*- lexical-binding: t; -*-

;; Copyright (C) 2022 Peter Stuart

;; This program is free software; you can redistribute it and/or
;; modify it under the terms of the GNU General Public License as
;; published by the Free Software Foundation, either version 3 of the
;; License, or (at your option) any later version.

;; This program is distributed in the hope that it will be useful, but
;; WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
;; General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see
;; <http://www.gnu.org/licenses/>.

;;; Commentary:

;; Unit tests for cargo-transient's command generation and completion.

;;; Code:

(require 'cl-lib)
(require 'compile)
(require 'ert)
(require 'ert-x)
(require 'json)
(require 'transient)
(require 'cargo-transient)

(defvar cargo-transient-tests--last-command nil
  "Command passed to `compile' by the most recent test invocation.")

(defvar cargo-transient-tests--last-directory nil
  "Default directory in effect when `compile' was last called.")

(defmacro cargo-transient-tests--with-mocked-cargo (workspace-manifest crate-manifest &rest body)
  "Run BODY with Cargo lookups and `compile' stubbed out.
WORKSPACE-MANIFEST is returned for `cargo locate-project --workspace'
and CRATE-MANIFEST for `cargo locate-project'."
  (declare (indent 2) (debug t))
  (macroexp-let2* nil ((workspace-manifest workspace-manifest)
                       (crate-manifest crate-manifest))
    `(let ((cargo-transient-cargo-path "cargo")
           (cargo-transient-tests--last-command nil)
           (cargo-transient-tests--last-directory nil))
       (cl-letf (((symbol-function 'shell-command-to-string)
                  (lambda (command)
                    (cond ((string-match-p "locate-project --workspace" command)
                           ,workspace-manifest)
                          ((string-match-p "locate-project" command)
                           ,crate-manifest)
                          (t ""))))
                 ((symbol-function 'compile)
                  (lambda (command &rest _)
                    (setq cargo-transient-tests--last-command command
                          cargo-transient-tests--last-directory default-directory))))
         ,@body))))

(defmacro cargo-transient-tests--with-saved-arguments (prefix arguments &rest body)
  "Run BODY as if ARGUMENTS, a list, were saved for the transient PREFIX.
Ignore any arguments and levels which were set or saved by the user."
  (declare (indent 2) (debug t))
  (macroexp-let2* nil ((prefix prefix) (arguments arguments))
    `(let ((transient-current-command nil)
           (transient-values (and ,arguments (list (cons ,prefix ,arguments))))
           (transient-levels nil)
           (transient-default-level 4))
       (cl-letf (((get ,prefix 'transient--prefix)
                  (clone (get ,prefix 'transient--prefix))))
         ;; Transient stores arguments set during this session here.
         (slot-makeunbound (get ,prefix 'transient--prefix) 'value)
         ,@body))))

(ert-deftest cargo-transient-tests-saved-test-arguments ()
  "Saved flags for `cargo test' aren't also used as the test name."
  (dolist (args '(("--offline") ("--offline" "some_test") ("some_test")))
    (cargo-transient-tests--with-saved-arguments 'cargo-transient--prefix-test args
      ;; The order depends on the version of transient.
      (should (equal (sort (flatten-list (transient-args 'cargo-transient--prefix-test))
                           #'string<)
                     args)))))

(ert-deftest cargo-transient-tests-fmt-runs-from-crate-root ()
  "Formatting from a crate's src directory uses the crate root as cwd."
  (let ((default-directory "/project/crates/sast-engine/src/"))
    (cargo-transient-tests--with-mocked-cargo
        "/project/Cargo.toml\n" "/project/crates/sast-engine/Cargo.toml\n"
      (cargo-transient-fmt)
      (should (equal cargo-transient-tests--last-command
                     "(cd /project/crates/sast-engine/ && cargo fmt )"))
      ;; Compilation errors are still resolved relative to the workspace.
      (should (equal cargo-transient-tests--last-directory "/project/")))))

(ert-deftest cargo-transient-tests-fmt-falls-back-without-manifest ()
  "Formatting falls back to the buffer's directory if no manifest is found."
  (let ((default-directory "/project/standalone/src/"))
    (cargo-transient-tests--with-mocked-cargo "" ""
      (cargo-transient-fmt)
      (should (equal cargo-transient-tests--last-command
                     "(cd /project/standalone/src/ && cargo fmt )")))))

(ert-deftest cargo-transient-tests-other-commands-keep-cwd ()
  "Commands other than fmt still run in the invoking buffer's directory."
  (let ((default-directory "/project/crates/sast-engine/src/"))
    (cargo-transient-tests--with-mocked-cargo
        "/project/Cargo.toml\n" "/project/crates/sast-engine/Cargo.toml\n"
      (cargo-transient--exec "build")
      (should (equal cargo-transient-tests--last-command
                     "(cd /project/crates/sast-engine/src/ && cargo build )")))))

(ert-deftest cargo-transient-tests-commands-outside-transient ()
  "Commands called outside of a transient use its saved arguments, if any."
  (pcase-dolist (`(,command ,prefix ,cargo-command)
                 '((cargo-transient-build cargo-transient--prefix-build "build")
                   (cargo-transient-check cargo-transient--prefix-check "check")
                   (cargo-transient-clean cargo-transient--prefix-clean "clean")
                   (cargo-transient-clippy cargo-transient--prefix-clippy "clippy")
                   (cargo-transient-clippy-fix cargo-transient--prefix-clippy
                                               "clippy --fix")
                   (cargo-transient-clippy-fix-all
                    cargo-transient--prefix-clippy
                    "clippy --fix --allow-dirty --allow-staged")
                   (cargo-transient-doc cargo-transient--prefix-doc "doc")
                   (cargo-transient-doc-open cargo-transient--prefix-doc "doc --open")
                   (cargo-transient-nextest cargo-transient--prefix-nextest
                                            "nextest run --show-progress=counter")
                   (cargo-transient-run cargo-transient--prefix-run "run")
                   (cargo-transient-test cargo-transient--prefix-test "test")))
    (let ((default-directory "/project/"))
      (cargo-transient-tests--with-mocked-cargo
          "/project/Cargo.toml\n" "/project/Cargo.toml\n"
        (cargo-transient-tests--with-saved-arguments prefix nil
          (call-interactively command)
          (should (equal cargo-transient-tests--last-command
                         (format "(cd /project/ && cargo %s )" cargo-command))))
        (cargo-transient-tests--with-saved-arguments prefix '("--offline")
          (call-interactively command)
          (should (equal cargo-transient-tests--last-command
                         (format "(cd /project/ && cargo %s --offline)"
                                 cargo-command))))))))

(ert-deftest cargo-transient-tests-metadata-ignores-stderr ()
  "Warnings printed by Cargo don't prevent metadata from being parsed."
  (skip-unless (not (eq system-type 'windows-nt)))
  (let* ((default-directory temporary-file-directory)
         (script (make-temp-file "cargo-transient-tests-" nil ".sh"
                                 "echo 'warning: unused key' >&2\necho '{\"packages\": []}'\n"))
         (cargo-transient-cargo-path (format "sh %s" (shell-quote-argument script))))
    (unwind-protect
        (should (equal (cargo-transient--metadata) '((packages . []))))
      (delete-file script))))

(ert-deftest cargo-transient-tests-null-device ()
  "Cargo's stderr is discarded using the system's null device."
  (let ((default-directory "/project/")
        (null-device "NUL")
        (commands nil))
    (cl-letf (((symbol-function 'shell-command-to-string)
               (lambda (command)
                 (push command commands)
                 "{}")))
      (cargo-transient--locate-project)
      (cargo-transient--metadata))
    (should (= (length commands) 2))
    (dolist (command commands)
      (should (string-suffix-p " 2>NUL" command)))))

(ert-deftest cargo-transient-tests-remote-directory ()
  "In a remote directory, compile on the remote host with local paths."
  (let ((default-directory "/ssh:host:/project/crates/engine/src/"))
    (cargo-transient-tests--with-mocked-cargo
        "/project/Cargo.toml\n" "/project/crates/engine/Cargo.toml\n"
      (cargo-transient--exec "build")
      (should (equal cargo-transient-tests--last-command
                     "(cd /project/crates/engine/src/ && cargo build )"))
      (should (equal cargo-transient-tests--last-directory "/ssh:host:/project/"))
      (cargo-transient-fmt)
      (should (equal cargo-transient-tests--last-command
                     "(cd /project/crates/engine/ && cargo fmt )"))
      (should (equal cargo-transient-tests--last-directory "/ssh:host:/project/")))))

(ert-deftest cargo-transient-tests-rearrange-args ()
  "Only arguments before an existing `--' are rearranged."
  (pcase-dolist (`(,args ,expected)
                 '((() ())
                   (("--release") ("--release"))
                   (("--nocapture" "--release") ("--release" "--" "--nocapture"))
                   (("--release" "--" "a" "--nocapture")
                    ("--release" "--" "a" "--nocapture"))
                   (("--nocapture" "--release" "--" "a")
                    ("--release" "--" "--nocapture" "a"))))
    (should (equal (cargo-transient--rearrange-args args) expected))))

(defconst cargo-transient-tests--metadata-json
  "{\"packages\": [
     {\"features\": {\"serde\": [], \"default\": [\"serde\"]},
      \"targets\": [{\"kind\": [\"lib\"], \"name\": \"a\"},
                  {\"kind\": [\"bin\"], \"name\": \"zeta\"},
                  {\"kind\": [\"example\"], \"name\": \"demo\"},
                  {\"kind\": [\"test\"], \"name\": \"integration\"}]},
     {\"features\": {\"serde\": [], \"async\": []},
      \"targets\": [{\"kind\": [\"bin\"], \"name\": \"alpha\"},
                  {\"kind\": [\"test\"], \"name\": \"integration\"}]}]}"
  "Sample `cargo metadata' output for a workspace with two packages.")

(ert-deftest cargo-transient-tests-feature-choices ()
  "Features shared by several packages are only listed once."
  (cl-letf (((symbol-function 'shell-command-to-string)
             (lambda (_) cargo-transient-tests--metadata-json)))
    (should (equal (cargo-transient--feature-choices)
                   '("async" "default" "serde")))))

(ert-deftest cargo-transient-tests-arguments-complete ()
  "Arguments which take targets or features offer those of their own kind."
  (cl-letf (((symbol-function 'shell-command-to-string)
             (lambda (_) cargo-transient-tests--metadata-json))
            ((symbol-function 'completing-read-multiple)
             (lambda (_prompt collection &rest _) collection)))
    (let ((completing-read-function (lambda (_prompt collection &rest _) collection)))
      (pcase-dolist (`(,argument ,choices)
                     '((cargo-transient--arg-bin ("alpha" "zeta"))
                       (cargo-transient--arg-example ("demo"))
                       (cargo-transient--arg-test ("integration"))
                       (cargo-transient--arg-features ("async" "default" "serde"))))
        (let ((reader (oref (get argument 'transient--suffix) reader)))
          (should (functionp reader))
          (should (equal (funcall reader "Prompt: " nil nil) choices)))))))

(ert-deftest cargo-transient-tests-target-choices ()
  "Target choices are sorted, unique and limited to the given kind."
  (cl-letf (((symbol-function 'shell-command-to-string)
             (lambda (_) cargo-transient-tests--metadata-json)))
    (should (equal (cargo-transient--target-choices "bin") '("alpha" "zeta")))
    (should (equal (cargo-transient--target-choices "example") '("demo")))
    (should (equal (cargo-transient--target-choices "test") '("integration")))))

(ert-deftest cargo-transient-tests-metadata-ignores-json-options ()
  "Metadata is parsed the same way whatever the user's json.el options."
  (cl-letf (((symbol-function 'shell-command-to-string)
             (lambda (_) cargo-transient-tests--metadata-json)))
    (let ((json-object-type 'hash-table)
          (json-array-type 'list)
          (json-key-type 'string))
      (should (equal (cargo-transient--target-choices "bin") '("alpha" "zeta")))
      (should (equal (cargo-transient--feature-choices)
                     '("async" "default" "serde"))))))

(ert-deftest cargo-transient-tests-arguments-initial-input ()
  "The current arguments are offered for editing, not used as choices."
  (let ((argument (clone (get 'cargo-transient--arg-arguments 'transient--suffix)))
        (transient-history nil)
        ;; Emacs 31 always does this if there's a current value.
        (transient-read-with-initial-input t))
    (oset argument value '("a" "b"))
    (cl-letf (((get 'cargo-transient--arg-arguments 'transient--suffix) argument)
              ((symbol-function 'completing-read-multiple)
               (lambda (_prompt table &optional _predicate _require-match
                                initial-input &rest _)
                 (should-not table)
                 (should (equal initial-input "a,b"))
                 '("c"))))
      (should (equal (transient-infix-read 'cargo-transient--arg-arguments)
                     '("c"))))))

(ert-deftest cargo-transient-tests-args-puts-trailing-arguments-last ()
  "Arguments after `--' come last, whatever order transient returns."
  (dolist (args '(("--release" ("--" "a" "b"))
                  (("--" "a" "b") "--release")))
    (cl-letf (((symbol-function 'transient-args) (lambda (_) args)))
      (should (equal (cargo-transient--args 'cargo-transient--prefix-run)
                     '("--release" "--" "a" "b"))))))

(ert-deftest cargo-transient-tests-shell-quoting ()
  "The directory and arguments are quoted for the shell."
  (let ((default-directory "/my project/"))
    (cargo-transient-tests--with-mocked-cargo
        "/my project/Cargo.toml\n" "/my project/Cargo.toml\n"
      (cargo-transient--exec "run" '("--" "a b; c" "$HOME"))
      (should (equal cargo-transient-tests--last-command
                     "(cd /my\\ project/ && cargo run -- a\\ b\\;\\ c \\$HOME)")))))

(ert-deftest cargo-transient-tests-menus ()
  "Every menu has unique keys and only refers to commands which exist."
  (let ((transient-levels nil)
        (prefixes nil))
    (mapatoms (lambda (symbol)
                (when (and (string-prefix-p "cargo-transient" (symbol-name symbol))
                           (fboundp symbol)
                           (get symbol 'transient--prefix))
                  (push symbol prefixes))))
    (should (memq 'cargo-transient prefixes))
    (should (memq 'cargo-transient--prefix-build prefixes))
    (dolist (prefix prefixes)
      (ert-info ((symbol-name prefix) :prefix "Menu: ")
        (let ((keys nil))
          (dolist (suffix (transient-suffixes prefix))
            (let ((key (oref suffix key)))
              ;; Transient's own commands use keys like "C-x s".
              (unless (string-prefix-p "C-" key)
                (should-not (member key keys))
                ;; Transient provides the commands for inline arguments,
                ;; which aren't functions in Emacs 28.
                (unless (cl-typep suffix 'transient-infix)
                  (should (commandp (oref suffix command))))
                (push key keys))))
          (should keys))))))

(ert-deftest cargo-transient-tests-compilation-buffer-name ()
  "The package's buffer name function takes precedence over the global one."
  (let ((default-directory "/project/")
        (compilation-buffer-name-function #'ignore)
        (name-function nil))
    (cargo-transient-tests--with-mocked-cargo
        "/project/Cargo.toml\n" "/project/Cargo.toml\n"
      (cl-letf (((symbol-function 'compile)
                 (lambda (&rest _)
                   (setq name-function compilation-buffer-name-function))))
        (let ((cargo-transient-compilation-buffer-name-function nil))
          (cargo-transient--exec "build")
          (should (eq name-function #'ignore)))
        (let ((cargo-transient-compilation-buffer-name-function #'identity))
          (cargo-transient--exec "build")
          (should (eq name-function #'identity)))))))

(ert-deftest cargo-transient-tests-project-prefixed-buffer-name ()
  "Buffer names are prefixed with the project's name, even in a subdirectory."
  (let ((default-directory "/work/my-project/src/"))
    (cl-letf (((symbol-function 'project-current)
               (lambda (&rest _) '(transient . "/work/my-project/"))))
      (should (equal (cargo-transient-project-prefixed-buffer-name "Compilation")
                     "*my-project-compilation*")))))

(ert-deftest cargo-transient-tests-choices-without-metadata ()
  "If Cargo fails, there are no choices and the error is only a message."
  (dolist (output '("" "error: could not find `Cargo.toml'"))
    (cl-letf (((symbol-function 'shell-command-to-string) (lambda (_) output)))
      (ert-with-message-capture messages
        (should-not (cargo-transient--target-choices "bin"))
        (should (string-match-p "Error reading targets" messages)))
      (ert-with-message-capture messages
        (should-not (cargo-transient--feature-choices))
        (should (string-match-p "Error reading features" messages))))))

(ert-deftest cargo-transient-tests-run-saved-arguments ()
  "Saved arguments for the program are passed to it after `--'."
  (let ((default-directory "/project/"))
    (cargo-transient-tests--with-mocked-cargo
        "/project/Cargo.toml\n" "/project/Cargo.toml\n"
      (cargo-transient-tests--with-saved-arguments
          'cargo-transient--prefix-run '("--release" ("--" "a" "b c"))
        (call-interactively #'cargo-transient-run))
      (should (equal cargo-transient-tests--last-command
                     "(cd /project/ && cargo run --release -- a b\\ c)")))))

(ert-deftest cargo-transient-tests-commands-inside-transient ()
  "Commands called from a transient use its current arguments."
  (let ((default-directory "/project/")
        (suffixes (cargo-transient-tests--with-saved-arguments
                      'cargo-transient--prefix-build '("--release")
                    (transient-suffixes 'cargo-transient--prefix-build))))
    (cargo-transient-tests--with-mocked-cargo
        "/project/Cargo.toml\n" "/project/Cargo.toml\n"
      (cargo-transient-tests--with-saved-arguments
          'cargo-transient--prefix-build '("--offline")
        (let ((transient-current-command 'cargo-transient--prefix-build)
              (transient-current-suffixes suffixes))
          (call-interactively #'cargo-transient-build)))
      (should (equal cargo-transient-tests--last-command
                     "(cd /project/ && cargo build --release)")))))

(ert-deftest cargo-transient-tests-test-saved-nocapture ()
  "Saved arguments for the test binary are passed to it after `--'."
  (let ((default-directory "/project/"))
    (cargo-transient-tests--with-mocked-cargo
        "/project/Cargo.toml\n" "/project/Cargo.toml\n"
      (cargo-transient-tests--with-saved-arguments
          'cargo-transient--prefix-test '("--nocapture" "--release")
        (call-interactively #'cargo-transient-test))
      (should (equal cargo-transient-tests--last-command
                     "(cd /project/ && cargo test --release -- --nocapture)")))))

(ert-deftest cargo-transient-tests-nextest-saved-arguments ()
  "Nextest's arguments are passed to it directly, not after `--'."
  (let ((default-directory "/project/"))
    (dolist (argument '("some_test" "--filterset=test(a) + test(b)"
                        "--run-ignored=all" "--retries=2" "--profile=ci"
                        "--no-capture" "--no-run" "--no-fail-fast"))
      (cargo-transient-tests--with-mocked-cargo
          "/project/Cargo.toml\n" "/project/Cargo.toml\n"
        (cargo-transient-tests--with-saved-arguments
            'cargo-transient--prefix-nextest (list argument)
          (call-interactively #'cargo-transient-nextest))
        (should (equal cargo-transient-tests--last-command
                       (format (concat "(cd /project/ && cargo nextest run "
                                       "--show-progress=counter %s)")
                               (shell-quote-argument argument))))))))

(provide 'cargo-transient-tests)

;;; cargo-transient-tests.el ends here
