;;; cargo-transient.el --- A transient UI for Cargo, Rust's package manager -*- lexical-binding: t -*-

;; Copyright (C) 2022 Peter Stuart

;; Author: Peter Stuart <peter@peterstuart.org>
;; Maintainer: Peter Stuart <peter@peterstuart.org>
;; Created: 6 Jun 2022
;; URL: https://github.com/peterstuart/cargo-transient
;; Version: 0.1.0
;; Keywords: tools, languages
;; Package-Requires: ((emacs "28.1"))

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

;; Provides a transient for Rust's cargo.

;; Usage:
;; M-x cargo-transient

;; Supported cargo commands:
;; - build
;; - check
;; - clean
;; - clippy
;; - doc
;; - fmt
;; - nextest
;; - run
;; - test

;; Not all commands and arguments are supported.  If cargo-transient
;; is missing support for something you need, please open a pull
;; request or file an issue at
;; <https://github.com/peterstuart/cargo-transient/>.

;; By default, all commands will share the same compilation buffer,
;; but that can be changed by customizing
;; `cargo-transient-compilation-buffer-name-function'.

;; See the info node `(transient)Top' for information on using
;; transients.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'project)
(require 'subr-x)
(require 'transient)

;;; Customize

(defgroup cargo-transient nil
  "A transient for cargo."
  :group 'tools
  :prefix "cargo-transient-")

(defcustom cargo-transient-compilation-buffer-name-function nil
  "Function to compute the name of a cargo compilation buffer.
It is equivalent to `project-compilation-buffer-name-function'."
  :group 'cargo-transient
  :type '(choice (const :tag "Default" nil)
                 (const :tag "Prefixed with root directory name"
                        cargo-transient-project-prefixed-buffer-name)
                 (function :tag "Custom function")))

(defun cargo-transient-project-prefixed-buffer-name (mode)
  "Return a compilation buffer name for MODE, prefixed with the project root."
  (let* ((project           (project-current))
         (default-directory (if project (project-root project) default-directory)))
    (project-prefixed-buffer-name mode)))

(defcustom cargo-transient-cargo-path "cargo"
  "Path to the cargo program."
  :group 'cargo-transient
  :type 'string)

;;; Utils

(defun cargo-transient--completing-read (generate-collection)
  "Return a function which will read a string using `completing-read'.

GENERATE-COLLECTION is a function which returns a list of strings."
  (lambda (prompt initial-input history)
    (completing-read prompt (funcall generate-collection) nil nil initial-input history)))

(defun cargo-transient--completing-read-multiple (generate-collection)
  "Return a function which will read a list of strings.

Uses `completing-read-multiple'.  GENERATE-COLLECTION is a
function which returns a list of strings."
  (lambda (prompt initial-input history)
    (completing-read-multiple prompt (funcall generate-collection) nil nil initial-input history)))

;;; Classes

(defclass cargo-transient--positional-option (transient-option)
  ((argument-regexp :initform "\\`\\([^-].*\\)"))
  "An option whose value is passed to cargo without a flag.
Its `argument' is empty, which would otherwise match every argument when
restoring a saved value, so only match those that aren't flags.")

;;; Transients

;;;###autoload (autoload 'cargo-transient "cargo-transient" nil t)
(transient-define-prefix cargo-transient ()
  "Interact with `cargo' in a transient."
  ["Commands"
   ("b" "Build" cargo-transient--prefix-build)
   ("c" "Check" cargo-transient--prefix-check)
   ("d" "Doc" cargo-transient--prefix-doc)
   ("f" "Format" cargo-transient-fmt)
   ("k" "Clean" cargo-transient--prefix-clean)
   ("l" "Clippy" cargo-transient--prefix-clippy)
   ("n" "Nextest" cargo-transient--prefix-nextest)
   ("r" "Run" cargo-transient--prefix-run)
   ("t" "Test" cargo-transient--prefix-test)
   ("!" "Command" cargo-transient-command)])

(transient-define-prefix cargo-transient--prefix-build ()
  "Run `cargo build'."
  :man-page "cargo-build"
  ["Target Selection"
   (cargo-transient--arg-all-targets)
   (cargo-transient--arg-bin)
   (cargo-transient--arg-bins)
   (cargo-transient--arg-example)
   (cargo-transient--arg-examples)
   (cargo-transient--arg-lib)
   (cargo-transient--arg-test)
   (cargo-transient--arg-tests)]
  ["Feature Selection"
   (cargo-transient--arg-features)
   (cargo-transient--arg-all-features)
   (cargo-transient--arg-no-default-features)]
  ["Compilation Options"
   (cargo-transient--arg-release)]
  ["Manifest Options"
   (cargo-transient--arg-offline)]
  ["Actions"
   ("b" "Build" cargo-transient-build)])

;;;###autoload
(defun cargo-transient-build (&rest args)
  "Run `cargo build' with the provided ARGS."
  (interactive (cargo-transient--args 'cargo-transient--prefix-build))
  (cargo-transient--exec "build" args))

(transient-define-prefix cargo-transient--prefix-check ()
  "Run `cargo check'."
  :man-page "cargo-check"
  ["Target Selection"
   (cargo-transient--arg-all-targets)
   (cargo-transient--arg-bin)
   (cargo-transient--arg-bins)
   (cargo-transient--arg-example)
   (cargo-transient--arg-examples)
   (cargo-transient--arg-lib)
   (cargo-transient--arg-test)
   (cargo-transient--arg-tests)]
  ["Feature Selection"
   (cargo-transient--arg-features)
   (cargo-transient--arg-all-features)
   (cargo-transient--arg-no-default-features)]
  ["Compilation Options"
   (cargo-transient--arg-release)]
  ["Manifest Options"
   (cargo-transient--arg-offline)]
  ["Actions"
   ("c" "Check" cargo-transient-check)])

;;;###autoload
(defun cargo-transient-check (&rest args)
  "Run `cargo check' with the provided ARGS."
  (interactive (cargo-transient--args 'cargo-transient--prefix-check))
  (cargo-transient--exec "check" args))

(transient-define-prefix cargo-transient--prefix-clean ()
  "Run `cargo clean'."
  :man-page "cargo-clean"
  ["Clean Options"
   (cargo-transient--arg-doc
    :description "Just the documentation directory"
    :key "-d")
   (cargo-transient--arg-release
    :description "Release artifacts"
    :key "-r")]
  ["Manifest Options"
   (cargo-transient--arg-offline)]
  ["Actions"
   ("k" "Clean" cargo-transient-clean)])

;;;###autoload
(defun cargo-transient-clean (&rest args)
  "Run `cargo clean' with the provided ARGS."
  (interactive (cargo-transient--args 'cargo-transient--prefix-clean))
  (cargo-transient--exec "clean" args))

(transient-define-prefix cargo-transient--prefix-clippy ()
  "Run `cargo clippy'."
  ["Clippy Options"
   ("-n"
    "Run Clippy only on the given crate, without linting the dependencies"
    "--no-deps")]
  ["Feature Selection"
   (cargo-transient--arg-features)
   (cargo-transient--arg-all-features)
   (cargo-transient--arg-no-default-features)]
  ["Target Selection"
   (cargo-transient--arg-all-targets)
   (cargo-transient--arg-bin)
   (cargo-transient--arg-bins)
   (cargo-transient--arg-example)
   (cargo-transient--arg-examples)
   (cargo-transient--arg-lib)
   (cargo-transient--arg-test)
   (cargo-transient--arg-tests)]
  ["Compilation Options"
   (cargo-transient--arg-release)]
  ["Manifest Options"
   (cargo-transient--arg-offline)]
  ["Actions"
   ("l" "Clippy" cargo-transient-clippy)
   ("f" "Fix" cargo-transient-clippy-fix)
   ("F" "Fix all" cargo-transient-clippy-fix-all)])

;;;###autoload
(defun cargo-transient-clippy (&rest args)
  "Run `cargo clippy' with the provided ARGS."
  (interactive (cargo-transient--args 'cargo-transient--prefix-clippy))
  (cargo-transient--exec "clippy" args))

;;;###autoload
(defun cargo-transient-clippy-fix (&rest args)
  "Automatically apply lint suggestions, with the provided ARGS."
  (interactive (cargo-transient--args 'cargo-transient--prefix-clippy))
  (cargo-transient--exec "clippy --fix" args))

;;;###autoload
(defun cargo-transient-clippy-fix-all (&rest args)
  "Automatically apply lint suggestions, with the provided ARGS.
Ignores dirty or staged status."
  (interactive (cargo-transient--args 'cargo-transient--prefix-clippy))
  (cargo-transient--exec "clippy --fix --allow-dirty --allow-staged" args))

(transient-define-prefix cargo-transient--prefix-doc ()
  "Run `cargo doc'."
  :man-page "cargo-doc"
  ["Documentation Options"
   ("-n"
    "Do not build documentation for dependencies"
    "--no-deps")
   ("-p"
    "Include non-public items in the documentation"
    "--document-private-items")]
  ["Target Selection"
   (cargo-transient--arg-bin)
   (cargo-transient--arg-bins)
   (cargo-transient--arg-example)
   (cargo-transient--arg-examples)
   (cargo-transient--arg-lib)]
  ["Feature Selection"
   (cargo-transient--arg-features)
   (cargo-transient--arg-all-features)
   (cargo-transient--arg-no-default-features)]
  ["Compilation Options"
   (cargo-transient--arg-release)]
  ["Manifest Options"
   (cargo-transient--arg-offline)]
  ["Actions"
   ("d" "Doc" cargo-transient-doc)
   ("o" "Open" cargo-transient-doc-open)])

;;;###autoload
(defun cargo-transient-doc (&rest args)
  "Run `cargo doc' with the provided ARGS."
  (interactive (cargo-transient--args 'cargo-transient--prefix-doc))
  (cargo-transient--exec "doc" args))

;;;###autoload
(defun cargo-transient-doc-open (&rest args)
  "Open the docs in a browser after building them with the provided ARGS."
  (interactive (cargo-transient--args 'cargo-transient--prefix-doc))
  (cargo-transient--exec "doc --open" args))

;;;###autoload
(defun cargo-transient-fmt ()
  "Run `cargo fmt' from the current crate's root.
`cargo fmt' selects formatting targets relative to the current
directory, so invoking it from e.g. a crate's `src' directory in a
multi-crate workspace can fail with \"Failed to find targets\"."
  (interactive)
  (let ((default-directory (cargo-transient--crate-root)))
    (cargo-transient--exec "fmt")))

(transient-define-prefix cargo-transient--prefix-nextest ()
  "Run `cargo nextest run'."
  ["Nextest Options"
   (cargo-transient--arg-test-test-name)
   (cargo-transient--arg-nextest-filterset)
   (cargo-transient--arg-nextest-run-ignored)
   (cargo-transient--arg-nextest-retries)
   (cargo-transient--arg-nextest-profile)
   ("-x"
    "Don't capture output, and run tests serially"
    "--no-capture")
   ("-c"
    "Compile, but don't run tests"
    "--no-run")
   ("-a"
    "Run all tests regardless of failure"
    "--no-fail-fast")]
  ["Target Selection"
   (cargo-transient--arg-bin)
   (cargo-transient--arg-bins)
   (cargo-transient--arg-example)
   (cargo-transient--arg-examples)
   (cargo-transient--arg-lib)
   (cargo-transient--arg-test)
   (cargo-transient--arg-tests)]
  ["Feature Selection"
   (cargo-transient--arg-features)
   (cargo-transient--arg-all-features)
   (cargo-transient--arg-no-default-features)]
  ["Compilation Options"
   (cargo-transient--arg-release)]
  ["Manifest Options"
   (cargo-transient--arg-offline)]
  ["Actions"
   ("n" "Nextest" cargo-transient-nextest)])

;;;###autoload
(defun cargo-transient-nextest (&rest args)
  "Run `cargo nextest run' with the provided ARGS.
This requires cargo-nextest, which is available at
<https://nexte.st/>."
  (interactive (cargo-transient--args 'cargo-transient--prefix-nextest))
  ;; By default, nextest shows a progress bar if it's run in a terminal,
  ;; which hides the results or garbles them in a compilation buffer.
  (cargo-transient--exec "nextest run --show-progress=counter" args))

(transient-define-argument cargo-transient--arg-nextest-filterset ()
  :description "Only run tests matching this filterset"
  :class 'transient-option
  :key "-s"
  :argument "--filterset=")

(transient-define-argument cargo-transient--arg-nextest-run-ignored ()
  :description "Run ignored tests"
  :class 'transient-option
  :key "-i"
  :argument "--run-ignored="
  :choices '("only" "all"))

(transient-define-argument cargo-transient--arg-nextest-retries ()
  :description "Number of retries for failing tests"
  :class 'transient-option
  :key "-R"
  :argument "--retries="
  :reader #'transient-read-number-N0)

(transient-define-argument cargo-transient--arg-nextest-profile ()
  :description "Nextest profile (not a Cargo profile)"
  :class 'transient-option
  :key "-p"
  :argument "--profile=")

(transient-define-prefix cargo-transient--prefix-run ()
  "Run `cargo run'."
  :man-page "cargo-run"
  ["Target Selection"
   (cargo-transient--arg-bin)
   (cargo-transient--arg-example)]
  ["Feature Selection"
   (cargo-transient--arg-features)
   (cargo-transient--arg-all-features)
   (cargo-transient--arg-no-default-features)]
  ["Compilation Options"
   (cargo-transient--arg-release)]
  ["Manifest Options"
   (cargo-transient--arg-offline)]
  ["Arguments"
   (cargo-transient--arg-arguments
    :description "Arguments to the binary")]
  ["Actions"
   ("r" "Run" cargo-transient-run)])

;;;###autoload
(defun cargo-transient-run (&rest args)
  "Run `cargo run' with the provided ARGS."
  (interactive (cargo-transient--args 'cargo-transient--prefix-run))
  (cargo-transient--exec "run" args))

(transient-define-prefix cargo-transient--prefix-test ()
  "Run `cargo test'."
  :man-page "cargo-test"
  ["Test Options"
   (cargo-transient--arg-test-test-name)
   ("-x"
    "Don't capture stdout/stderr of each task"
    "--nocapture")
   ("-c"
    "Compile, but don't run tests"
    "--no-run")
   ("-a"
    "Run all tests regardless of failure."
    "--no-fail-fast")]
  ["Target Selection"
   (cargo-transient--arg-bin)
   (cargo-transient--arg-bins)
   (cargo-transient--arg-doc)
   (cargo-transient--arg-example)
   (cargo-transient--arg-examples)
   (cargo-transient--arg-lib)
   (cargo-transient--arg-test)
   (cargo-transient--arg-tests)]
  ["Feature Selection"
   (cargo-transient--arg-features)
   (cargo-transient--arg-all-features)
   (cargo-transient--arg-no-default-features)]
  ["Compilation Options"
   (cargo-transient--arg-release)]
  ["Manifest Options"
   (cargo-transient--arg-offline)]
  ["Actions"
   ("t" "Test" cargo-transient-test)])

;;;###autoload
(defun cargo-transient-test (&rest args)
  "Run `cargo test' with the provided ARGS."
  (interactive (cargo-transient--args 'cargo-transient--prefix-test))
  (cargo-transient--exec "test" args))

(transient-define-argument cargo-transient--arg-test-test-name ()
  :description "Only run tests containing this string in their names"
  :class 'cargo-transient--positional-option
  :key "-n"
  :argument "")

;;;###autoload
(defun cargo-transient-command ()
  "Run a cargo command."
  (interactive)
  (let* ((prompt  (format "Async shell command in %s: " (abbreviate-file-name default-directory)))
         (command (read-shell-command prompt (format "%s " cargo-transient-cargo-path))))
    (async-shell-command command)))

;;; Target Selection

(transient-define-argument cargo-transient--arg-all-targets ()
  :description "All targets"
  :key "-a"
  :argument "--all-targets")

(transient-define-argument cargo-transient--arg-bin ()
  :description "Only the specified binary"
  :class 'transient-option
  :key "-b"
  :argument "--bin="
  :reader (cargo-transient--completing-read
           (lambda () (cargo-transient--target-choices "bin"))))

(transient-define-argument cargo-transient--arg-bins ()
  :description "All binary targets"
  :key "-B"
  :argument "--bins")

(transient-define-argument cargo-transient--arg-doc ()
  :description "Only this library's documentation"
  :key "-d"
  :argument "--doc")

(transient-define-argument cargo-transient--arg-example ()
  :description "Only the specified example"
  :class 'transient-option
  :multi-value 'repeat
  :key "-e"
  :argument "--example="
  :reader (cargo-transient--completing-read-multiple
           (lambda () (cargo-transient--target-choices "example"))))

(transient-define-argument cargo-transient--arg-examples ()
  :description "All examples"
  :key "-E"
  :argument "--examples")

(transient-define-argument cargo-transient--arg-lib ()
  :description "Only this package's library"
  :key "-l"
  :argument "--lib")

(transient-define-argument cargo-transient--arg-test ()
  :description "Only the specified test target"
  :class 'transient-option
  :multi-value 'repeat
  :key "-t"
  :argument "--test="
  :reader (cargo-transient--completing-read-multiple
           (lambda () (cargo-transient--target-choices "test"))))

(transient-define-argument cargo-transient--arg-tests ()
  :description "All tests"
  :key "-T"
  :argument "--tests")

;;; Feature Selection

(transient-define-argument cargo-transient--arg-features ()
  :description "Features"
  :class 'transient-option
  :multi-value 'repeat
  :key "-f"
  :argument "--features="
  :reader (cargo-transient--completing-read-multiple #'cargo-transient--feature-choices))

(transient-define-argument cargo-transient--arg-all-features ()
  :description "All available features"
  :key "-F"
  :argument "--all-features")

(transient-define-argument cargo-transient--arg-no-default-features ()
  :description "Do not activate the default features"
  :key "-g"
  :argument "--no-default-features")

;;; Compilation Options

(transient-define-argument cargo-transient--arg-release ()
  :description "Release mode, with optimizations"
  :shortarg "-r"
  :argument "--release")

;;; Manifest Options

(transient-define-argument cargo-transient--arg-offline ()
  :description "Without accessing the network"
  :key "-u"
  :argument "--offline")

;;; Arguments

(transient-define-argument cargo-transient--arg-arguments ()
  :description "Arguments"
  :class 'transient-option
  :key "--"
  :argument "--"
  :prompt "Arguments: "
  :multi-value 'rest)

;;; Private Functions

(defconst cargo-transient--post-args
  '("--nocapture")
  "Arguments that must appear after a trailing `--' in cargo's arguments.")

(defun cargo-transient--post-arg-p (arg)
  "Return non-nil if ARG must appear after a trailing `--' argument."
  (member arg cargo-transient--post-args))

(defun cargo-transient--rearrange-args (args)
  "Rearrange ARGS so that any that must trail `--' come after it.

If rearranging is necessary and ARGS does not already contain
`--', it will be added.  Arguments which already follow a `--' are
left in place."
  (let* ((trailing  (member "--" args))
         (leading   (butlast args (length trailing)))
         (pre-args  (cl-remove-if #'cargo-transient--post-arg-p leading))
         (post-args (cl-remove-if-not #'cargo-transient--post-arg-p leading)))
    (if (null post-args)
        args
      (append pre-args '("--") post-args (cdr trailing)))))

(defun cargo-transient--locate-project (&optional workspace)
  "Return the path to the nearest Cargo.toml from `default-directory'.
If WORKSPACE is non-nil, return the workspace's Cargo.toml instead.
If `default-directory' is remote, the returned path is too.
Return nil if Cargo cannot locate a manifest."
  (let ((output (string-trim
                 (shell-command-to-string
                  (format "%s locate-project %s--message-format=plain 2>%s"
                          cargo-transient-cargo-path
                          (if workspace "--workspace " "")
                          (null-device))))))
    (unless (string-empty-p output)
      ;; Cargo doesn't know about TRAMP, so its output is local to the
      ;; host it ran on.
      (concat (file-remote-p default-directory) output))))

(defun cargo-transient--workspace-root ()
  "Return the workspace root directory for the project at `default-directory'.
Falls back to `default-directory' if it cannot be determined."
  (let ((manifest (cargo-transient--locate-project t)))
    (if manifest
        (file-name-directory manifest)
      default-directory)))

(defun cargo-transient--crate-root ()
  "Return the crate root directory for the project at `default-directory'.
Falls back to `default-directory' if it cannot be determined."
  (let ((manifest (cargo-transient--locate-project)))
    (if manifest
        (file-name-directory manifest)
      default-directory)))

(defun cargo-transient--args (prefix)
  "Return a list of arguments for the transient command PREFIX.
If the current command wasn't invoked from PREFIX, return the set,
saved or default arguments for PREFIX."
  (let* ((args     (transient-args prefix))
         ;; Any arguments following `--' are in a list beginning with
         ;; it.  That needs to be last, but the order of the arguments
         ;; depends on the version of transient.
         (trailing (assoc "--" args))
         (leading  (flatten-list (remq trailing args))))
    (cargo-transient--rearrange-args (append leading trailing))))

(defun cargo-transient--exec (command &optional args)
  "Run `cargo COMMAND ARGS'."
  (let* ((cargo-args        (if args (mapconcat #'shell-quote-argument args " ") ""))
         (cwd               default-directory)
         (workspace-root    (cargo-transient--workspace-root))
         ;; Since default-directory is set below to the workspace
         ;; root, we need to cd into the original cwd. Using a
         ;; subshell avoids `compile' changing the default-directory
         ;; of the current buffer (it looks for "cd" at the beginning
         ;; of the command).
         (command           (format "(cd %s && %s %s %s)"
                                    (shell-quote-argument
                                     (file-local-name (expand-file-name cwd)))
                                    cargo-transient-cargo-path
                                    command
                                    cargo-args))
         (compilation-buffer-name-function (or cargo-transient-compilation-buffer-name-function
                                               compilation-buffer-name-function))
         ;; Cargo reports errors relative to the workspace root, so we
         ;; need to set the default-directory to the workspace root
         ;; for compilation-mode to find the files.
         (default-directory workspace-root))
    (compile command)))

(defun cargo-transient--metadata ()
  "Run `cargo metadata' and return the parsed JSON as an alist."
  ;; Bind the json.el options that the accessors below rely on, in case
  ;; the user has changed them.
  (let ((json-object-type 'alist)
        (json-array-type  'vector)
        (json-key-type    nil))
    (json-read-from-string
     (shell-command-to-string
      ;; Discard stderr, since any warnings would make the JSON invalid.
      (format "%s metadata --no-deps --format-version 1 2>%s"
              cargo-transient-cargo-path
              (null-device))))))

(defun cargo-transient--packages-from-metadata (metadata)
  "Return the packages from the given METADATA."
  (alist-get 'packages metadata))

(defun cargo-transient--targets-from-package (package)
  "Return the targets from the given PACKAGE."
  (append (alist-get 'targets package) nil))

(defun cargo-transient--target-kind-p (target kind)
  "Return non-nil if TARGET is a target of KIND, e.g. \"bin\"."
  (equal (alist-get 'kind target) (vector kind)))

(defun cargo-transient--target-name (target)
  "Return the name of TARGET."
  (alist-get 'name target))

(defun cargo-transient--target-choices (kind)
  "Return a sorted list of names of KIND targets for the current project.
KIND is a string, e.g. \"bin\", \"example\" or \"test\"."
  (condition-case err
      (let* ((metadata (cargo-transient--metadata))
             (packages (cargo-transient--packages-from-metadata metadata))
             (targets  (cl-remove-if-not
                        (lambda (target) (cargo-transient--target-kind-p target kind))
                        (mapcan #'cargo-transient--targets-from-package packages)))
             (names    (mapcar #'cargo-transient--target-name targets)))
        (sort (delete-dups names) #'string<))
    (error
     (message "Error reading targets from metadata: %s" err)
     '())))

(defun cargo-transient--features-from-package (package)
  "Return the features from the given PACKAGE."
  (let ((features (append (alist-get 'features package) nil)))
    (mapcar (lambda (feature) (symbol-name (car feature))) features)))

(defun cargo-transient--feature-choices ()
  "Return a sorted list of features for the current project."
  (condition-case err
      (let* ((metadata (cargo-transient--metadata))
             (packages (cargo-transient--packages-from-metadata metadata))
             (features (mapcan #'cargo-transient--features-from-package packages)))
        (sort (delete-dups features) #'string<))
    (error
     (message "Error reading features from metadata: %s" err)
     '())))

(provide 'cargo-transient)

;;; cargo-transient.el ends here
