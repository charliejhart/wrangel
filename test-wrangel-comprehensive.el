#!/usr/bin/emacs --script
;;; test-wrangel-comprehensive.el --- Comprehensive test for wrangel -*- lexical-binding: t; -*-

;; This script provides comprehensive testing for the wrangel package
;; Run with: emacs --batch -l test-wrangel-comprehensive.el

;;; Code:

;; Set up load path for current directory
(add-to-list 'load-path (file-name-directory (or load-file-name buffer-file-name)))

;; Load required built-in libraries explicitly
(require 'cl-lib)
(require 'json)
(require 'org)
(require 'org-id)

;; Check if gptel is available
(defvar gptel-available-p nil)
(condition-case err
    (progn
      (require 'gptel)
      (setq gptel-available-p t)
      (message "✓ gptel.el is available"))
  (error
   (message "❌ gptel.el is NOT available")
   (message "   Install with: M-x package-install RET gptel")
   (message "   Or clone from: https://github.com/karthink/gptel")
   (message "   Continuing with mock implementation...")))

;; Mock gptel implementation when not available
(unless gptel-available-p
  (defun gptel-request (text &rest args)
    "Mock gptel-request function for testing."
    (let ((callback (plist-get args :callback))
          (system (plist-get args :system)))
      (when callback
        (cond
         ;; Mock todo response - FIXED JSON format
         ((string-match-p "extract actionable todos" system)
          (funcall callback 
                   "{\"todos\": [{\"text\": \"TODO Test extracted item\", \"category\": \"inbox\"}, {\"text\": \"TODO Another test item\", \"category\": \"goals\"}]}" 
                   nil))
         ;; Mock ideas response - FIXED JSON format with proper structure
         ((string-match-p "atomic ideas" system)
          (funcall callback 
                   "{\"ideas\": [{\"title\": \"Test Atomic Idea\", \"content\": \"This is a comprehensive test of an atomic idea that should be properly formatted and stored.\", \"category\": \"testing\", \"tags\": [\"testing\", \"atomic-ideas\"]}]}" 
                   nil))
         ;; Mock TLDR response
         ((string-match-p "TLDR" system)
          (funcall callback "This is a comprehensive test TLDR summary that demonstrates the functionality working correctly." nil))
         ;; Default response
         (t (funcall callback "Mock response for testing" nil))))))
  
  ;; Provide mock gptel feature
  (provide 'gptel))

;; Load wrangel modules
(message "Loading wrangel modules...")
(condition-case err
    (progn
      (require 'wrangel-prompts)
      (require 'wrangel-utils)
      (require 'wrangel)
      (message "✓ wrangel modules loaded successfully"))
  (error
   (message "❌ Failed to load wrangel modules: %s" err)
   (kill-emacs 1)))

;; Test configuration
(defvar test-temp-dir (make-temp-file "wrangel-comprehensive-test" t))
(defvar test-org-dir (expand-file-name "org" test-temp-dir))
(defvar test-zettel-dir (expand-file-name "zettel" test-temp-dir))

(message "Test directory: %s" test-temp-dir)

;; Configure wrangel for testing
(setq wrangel-todo-directory test-org-dir)
(setq wrangel-org-nodes-directory test-zettel-dir)
(setq wrangel-digest-file (expand-file-name "digest.org" test-org-dir))

;; Create test directories
(make-directory test-org-dir t)
(make-directory test-zettel-dir t)

;; Test Functions
(defun test-json-parsing-detailed ()
  "Test JSON parsing with detailed output."
  (message "\n=== Testing JSON Parsing ===")
  
  ;; Test valid todo JSON
  (let* ((valid-todo-json "{\"todos\": [{\"text\": \"TODO Test item\", \"category\": \"inbox\"}]}")
         (parsed-todos (wrangel--parse-todo-json-response valid-todo-json)))
    (if parsed-todos
        (progn
          (message "✓ TODO JSON parsing successful")
          (message "  Parsed %d todos" (length parsed-todos))
          (dolist (todo parsed-todos)
            (message "    - Text: %s" (plist-get todo :text))
            (message "    - Category: %s" (plist-get todo :category))))
      (message "❌ TODO JSON parsing failed")))
  
  ;; Test valid ideas JSON
  (let* ((valid-ideas-json "{\"ideas\": [{\"title\": \"Test Title\", \"content\": \"Test content\", \"category\": \"test\", \"tags\": [\"tag1\"]}]}")
         (parsed-ideas (wrangel--parse-ideas-json-response valid-ideas-json)))
    (if parsed-ideas
        (progn
          (message "✓ IDEAS JSON parsing successful")
          (message "  Parsed %d ideas" (length parsed-ideas))
          (dolist (idea parsed-ideas)
            (message "    - Title: %s" (plist-get idea :title))
            (message "    - Content: %s" (plist-get idea :content))
            (message "    - Category: %s" (plist-get idea :category))))
      (message "❌ IDEAS JSON parsing failed")))
  
  ;; Test invalid JSON
  (let ((invalid-json "invalid json"))
    (if (wrangel--parse-todo-json-response invalid-json)
        (message "❌ Should have failed on invalid JSON")
      (message "✓ Invalid JSON handled correctly"))))

(defun test-file-operations-detailed ()
  "Test file operations with detailed verification."
  (message "\n=== Testing File Operations ===")
  
  ;; Test org file creation
  (let ((test-content "TODO Test file operation"))
    (wrangel--append-to-org-file-generic "test-file.org" #'wrangel--org-todo-formatter test-content)
    (let ((test-file-path (expand-file-name "test-file.org" test-org-dir)))
      (if (file-exists-p test-file-path)
          (progn
            (message "✓ Org file created: %s" test-file-path)
            (with-temp-buffer
              (insert-file-contents test-file-path)
              (let ((contents (buffer-string)))
                (if (string-match-p "\\* TODO Test file operation" contents)
                    (message "✓ File contents correct")
                  (message "❌ File contents incorrect: %s" contents)))))
        (message "❌ Org file was not created"))))
  
  ;; Test org-node creation
  (let* ((test-idea '(:title "Test Node Creation" 
                     :content "This is a test for org-node creation functionality."
                     :category "testing"
                     :tags ("testing" "org-nodes")))
         (node-id (wrangel--create-org-node-for-idea test-idea)))
    (if (and node-id (stringp node-id))
        (progn
          (message "✓ Org-node created with ID: %s" node-id)
          (let ((zettel-files (directory-files test-zettel-dir nil "\\.org$")))
            (if zettel-files
                (progn
                  (message "✓ Zettel files created: %d" (length zettel-files))
                  (dolist (file zettel-files)
                    (message "    - %s" file)))
              (message "❌ No zettel files found"))))
      (message "❌ Org-node creation failed"))))

(defun test-integration-with-verification ()
  "Test integration and verify results."
  (message "\n=== Testing Integration ===")
  
  ;; Test todo extraction
  (message "Testing todo extraction...")
  (wrangel-todo-from-text "I need to complete the project documentation and schedule a meeting with the team.")
  (sleep-for 0.2)  ; Wait for async callback
  
  ;; Test ideas extraction  
  (message "Testing ideas extraction...")
  (wrangel-ideas-from-text "Functional programming emphasizes immutability, which reduces bugs and makes code easier to reason about. This principle is especially important in concurrent systems.")
  (sleep-for 0.2)  ; Wait for async callback
  
  ;; Test TLDR
  (message "Testing TLDR generation...")
  (wrangel-tldr-from-text "This is a lengthy document about software engineering best practices. It covers topics like code organization, testing strategies, and documentation standards. The main point is that good practices lead to maintainable code.")
  (sleep-for 0.2)  ; Wait for async callback
  
  ;; Verify results
  (message "\n=== Verifying Results ===")
  
  ;; Check org files
  (let ((org-files (directory-files test-org-dir nil "\\.org$")))
    (if org-files
        (progn
          (message "✓ Org files created: %d" (length org-files))
          (dolist (file org-files)
            (let ((file-path (expand-file-name file test-org-dir)))
              (message "    - %s" file)
              (when (file-exists-p file-path)
                (with-temp-buffer
                  (insert-file-contents file-path)
                  (let ((contents (buffer-string)))
                    (message "      Content preview: %s" 
                             (substring contents 0 (min 50 (length contents))))))))))
      (message "❌ No org files created")))
  
  ;; Check zettel files
  (let ((zettel-files (directory-files test-zettel-dir nil "\\.org$")))
    (if zettel-files
        (progn
          (message "✓ Zettel files created: %d" (length zettel-files))
          (dolist (file zettel-files)
            (let ((file-path (expand-file-name file test-zettel-dir)))
              (message "    - %s" file)
              (when (file-exists-p file-path)
                (with-temp-buffer
                  (insert-file-contents file-path)
                  (let ((contents (buffer-string)))
                    (if (string-match-p ":ID:" contents)
                        (message "      ✓ Contains proper org-node structure")
                      (message "      ❌ Missing org-node structure"))))))))
      (message "⚠  No zettel files created"))))

(defun test-digest-functionality ()
  "Test digest functionality."
  (message "\n=== Testing Digest Functionality ===")
  (message "Running digest extraction...")
  (wrangel-digest-from-text "This is a comprehensive test of the digest functionality. We want to extract todos, create atomic ideas, and generate a TLDR summary. This should demonstrate the full workflow of the wrangel package.")
  (sleep-for 1.0)  ; Wait longer for digest processing
  
  ;; Check if digest file was created
  (if (file-exists-p wrangel-digest-file)
      (progn
        (message "✓ Digest file created: %s" wrangel-digest-file)
        (with-temp-buffer
          (insert-file-contents wrangel-digest-file)
          (let ((contents (buffer-string)))
            (message "Digest file preview:")
            (message "%s" (substring contents 0 (min 200 (length contents)))))))
    (message "⚠  No digest file created")))

(defun cleanup-test-files ()
  "Clean up test files."
  (message "\n=== Cleanup ===")
  (when (file-directory-p test-temp-dir)
    (message "Test files are in: %s" test-temp-dir)
    (message "Files will be preserved for inspection.")
    (message "Delete manually when no longer needed:")
    (message "  rm -rf %s" test-temp-dir)))

(defun run-comprehensive-tests ()
  "Run all comprehensive tests."
  (message "🧪 WRANGEL COMPREHENSIVE TEST SUITE")
  (message "=====================================")
  (message "GPTel Available: %s" (if gptel-available-p "YES" "NO (using mock)"))
  
  ;; Run tests
  (test-json-parsing-detailed)
  (test-file-operations-detailed)
  (test-integration-with-verification)
  (test-digest-functionality)
  
  (message "\n🎯 TEST SUMMARY")
  (message "================")
  (message "✓ JSON parsing functionality tested")
  (message "✓ File operations tested")
  (message "✓ Integration with %s tested" (if gptel-available-p "real gptel" "mock gptel"))
  (message "✓ Digest functionality tested")
  
  (cleanup-test-files)
  
  (message "\n📋 NEXT STEPS")
  (message "==============")
  (unless gptel-available-p
    (message "1. Install gptel.el: M-x package-install RET gptel"))
  (message "2. Configure gptel with your API key")
  (message "3. Test with real LLM responses")
  (message "4. Check created files for proper formatting")
  
  (message "\n🎉 Comprehensive testing completed!"))

;; Run tests when executed as script
(when noninteractive
  (condition-case err
      (run-comprehensive-tests)
    (error
     (message "❌ COMPREHENSIVE TEST FAILED: %s" err)
     (kill-emacs 1)))
  
  (kill-emacs 0))

(provide 'test-wrangel-comprehensive)

;;; test-wrangel-comprehensive.el ends here
