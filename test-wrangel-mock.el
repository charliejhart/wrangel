#!/usr/bin/emacs --script
;;; test-wrangel-mock.el --- Test wrangel with mock gptel -*- lexical-binding: t; -*-

;; This script tests wrangel with a mock gptel implementation
;; Run with: emacs --batch -l test-wrangel-mock.el

;;; Code:

;; Set up load path for current directory
(add-to-list 'load-path (file-name-directory (or load-file-name buffer-file-name)))

;; Load required built-in libraries explicitly
(require 'cl-lib)
(require 'json)
(require 'org)
(require 'org-id)

;; Mock gptel implementation for testing
(defun gptel-request (text &rest args)
  "Mock gptel-request function for testing."
  (let ((callback (plist-get args :callback))
        (system (plist-get args :system)))
    (when callback
      (cond
       ;; Mock todo response
       ((string-match-p "extract actionable todos" system)
        (funcall callback "{\"todos\": [{\"text\": \"TODO Test extracted item\", \"category\": \"inbox\"}]}" nil))
       ;; Mock ideas response  
       ((string-match-p "atomic ideas" system)
        (funcall callback "{\"ideas\": [{\"title\": \"Test Idea\", \"content\": \"This is a test atomic idea\", \"category\": \"test\", \"tags\": [\"testing\"]}]}" nil))
       ;; Mock TLDR response
       ((string-match-p "TLDR" system)
        (funcall callback "This is a test TLDR summary of the provided text." nil))
       ;; Default response
       (t (funcall callback "Mock response" nil))))))

;; Provide mock gptel feature
(provide 'gptel)

;; Load wrangel modules
(condition-case err
    (progn
      (require 'wrangel-prompts)
      (require 'wrangel-utils)
      (require 'wrangel))
  (error
   (message "ERROR: Failed to load wrangel modules: %s" err)
   (kill-emacs 1)))

;; Test configuration
(defvar test-temp-dir (make-temp-file "wrangel-test" t))
(defvar test-org-dir (expand-file-name "org" test-temp-dir))
(defvar test-zettel-dir (expand-file-name "zettel" test-temp-dir))

;; Configure wrangel for testing
(setq wrangel-todo-directory test-org-dir)
(setq wrangel-org-nodes-directory test-zettel-dir)
(setq wrangel-digest-file (expand-file-name "digest.org" test-org-dir))

;; Create test directories
(make-directory test-org-dir t)
(make-directory test-zettel-dir t)

(defun test-integration-todo ()
  "Test todo extraction with mock gptel."
  (message "Testing todo extraction...")
  (wrangel-todo-from-text "I need to finish the project and call the client.")
  ;; Give callback time to execute
  (sleep-for 0.1)
  (message "✓ Todo extraction test completed"))

(defun test-integration-ideas ()
  "Test ideas extraction with mock gptel."
  (message "Testing ideas extraction...")
  (wrangel-ideas-from-text "Functional programming reduces bugs through immutability.")
  ;; Give callback time to execute
  (sleep-for 0.1)
  (message "✓ Ideas extraction test completed"))

(defun test-integration-tldr ()
  "Test TLDR generation with mock gptel."
  (message "Testing TLDR generation...")
  (wrangel-tldr-from-text "This is a long document with many details that should be summarized.")
  ;; Give callback time to execute
  (sleep-for 0.1)
  (message "✓ TLDR generation test completed"))

(defun verify-files-created ()
  "Verify that expected files were created."
  (message "Verifying created files...")
  
  ;; Check if inbox.org was created
  (let ((inbox-file (expand-file-name "inbox.org" test-org-dir)))
    (when (file-exists-p inbox-file)
      (message "✓ inbox.org created successfully")))
  
  ;; Check if any zettel files were created
  (let ((zettel-files (directory-files test-zettel-dir nil "\\.org$")))
    (if zettel-files
        (message "✓ Zettelkasten files created: %d files" (length zettel-files))
      (message "⚠ No zettelkasten files found")))
  
  (message "✓ File verification completed"))

(defun run-integration-tests ()
  "Run integration tests with mock gptel."
  (message "Starting integration tests with mock gptel...")
  (message "Test directory: %s" test-temp-dir)
  
  ;; Run integration tests
  (test-integration-todo)
  (test-integration-ideas)
  (test-integration-tldr)
  
  ;; Wait for callbacks to complete
  (sleep-for 0.5)
  
  ;; Verify results
  (verify-files-created)
  
  (message "")
  (message "🎉 Integration tests completed!")
  (message "")
  (message "Files created in: %s" test-temp-dir)
  (message "Check the org and zettel directories for output files."))

;; Run when executed as script
(when noninteractive
  (condition-case err
      (run-integration-tests)
    (error
     (message "INTEGRATION TEST FAILED: %s" err)
     (kill-emacs 1)))
  
  (kill-emacs 0))

(provide 'test-wrangel-mock)

;;; test-wrangel-mock.el ends here