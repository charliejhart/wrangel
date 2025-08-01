#!/usr/bin/emacs --script
;;; test-wrangel.el --- Test script for wrangel package -*- lexical-binding: t; -*-

;; This is a self-contained test script for the wrangel Emacs package
;; Run with: emacs --batch -l test-wrangel.el

;;; Code:

;; Set up load path for current directory
(add-to-list 'load-path (file-name-directory (or load-file-name buffer-file-name)))

;; Load required built-in libraries explicitly
(require 'cl-lib)
(require 'json)
(require 'org)
(require 'org-id)

;; Test if gptel is available - this is the main external dependency
(condition-case err
    (require 'gptel)
  (error
   (message "ERROR: gptel.el is not available. Please install gptel.el first.")
   (message "Install via: M-x package-install RET gptel")
   (message "Or clone from: https://github.com/karthink/gptel")
   (kill-emacs 1)))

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

;; Test functions
(defun test-wrangel-basic-loading ()
  "Test that wrangel loads correctly and basic functions are defined."
  (message "Testing basic loading...")
  
  ;; Check that main functions are defined
  (let ((required-functions '(wrangel-todo-from-buffer
                             wrangel-todo-from-region
                             wrangel-todo-from-text
                             wrangel-ideas-from-text
                             wrangel-tldr-from-buffer
                             wrangel-tldr-from-region
                             wrangel-tldr-from-text
                             wrangel-digest-from-buffer
                             wrangel-digest-from-region
                             wrangel-digest-from-text)))
    (dolist (func required-functions)
      (unless (fboundp func)
        (message "ERROR: Function %s is not defined" func)
        (kill-emacs 1))))
  
  ;; Check that prompts are defined
  (let ((required-prompts '(wrangel-system-prompt
                           wrangel-ideas-system-prompt
                           wrangel-tldr-system-prompt)))
    (dolist (prompt required-prompts)
      (unless (boundp prompt)
        (message "ERROR: Prompt variable %s is not defined" prompt)
        (kill-emacs 1))))
  
  (message "✓ Basic loading test passed"))

(defun test-wrangel-helper-functions ()
  "Test internal helper functions."
  (message "Testing helper functions...")
  
  ;; Test directory creation
  (let ((test-dir (expand-file-name "test-subdir" test-temp-dir)))
    (wrangel--ensure-directory-exists test-dir)
    (unless (file-directory-p test-dir)
      (message "ERROR: Directory creation failed")
      (kill-emacs 1)))
  
  ;; Test text validation
  (unless (wrangel--validate-text-content "some text")
    (message "ERROR: Text validation failed for valid text")
    (kill-emacs 1))
  
  (when (wrangel--validate-text-content "   \n  \t  ")
    (message "ERROR: Text validation should fail for empty/whitespace text")
    (kill-emacs 1))
  
  ;; Test org formatting
  (let ((formatted (wrangel--org-todo-formatter "Test todo item")))
    (unless (string= formatted "* Test todo item\n")
      (message "ERROR: Org formatting failed. Got: %s" formatted)
      (kill-emacs 1)))
  
  (message "✓ Helper functions test passed"))

(defun test-wrangel-json-parsing ()
  "Test JSON parsing functions."
  (message "Testing JSON parsing...")
  
  ;; Test todo JSON parsing
  (let* ((test-json "{\"todos\": [{\"text\": \"TODO Test item\", \"category\": \"inbox\"}]}")
         (parsed (wrangel--parse-todo-json-response test-json)))
    (unless (and parsed
                 (= (length parsed) 1)
                 (string= (plist-get (car parsed) :text) "TODO Test item")
                 (string= (plist-get (car parsed) :category) "inbox"))
      (message "ERROR: Todo JSON parsing failed. Got: %S" parsed)
      (kill-emacs 1)))
  
  ;; Test ideas JSON parsing
  (let* ((test-json "{\"ideas\": [{\"title\": \"Test Idea\", \"content\": \"Test content\", \"category\": \"test\", \"tags\": [\"tag1\", \"tag2\"]}]}")
         (parsed (wrangel--parse-ideas-json-response test-json)))
    (unless (and parsed
                 (= (length parsed) 1))
      (message "ERROR: Ideas JSON parsing failed. Got: %S" parsed)
      (kill-emacs 1)))
  
  ;; Test malformed JSON handling
  (let ((parsed (wrangel--parse-todo-json-response "invalid json")))
    (when parsed
      (message "ERROR: Should return nil for malformed JSON")
      (kill-emacs 1)))
  
  (message "✓ JSON parsing test passed"))

(defun test-wrangel-file-operations ()
  "Test file writing operations."
  (message "Testing file operations...")
  
  ;; Test org file writing
  (let ((test-file (expand-file-name "test.org" test-org-dir)))
    (wrangel--append-to-org-file-generic "test.org" #'wrangel--org-todo-formatter "TODO Test item")
    (unless (file-exists-p test-file)
      (message "ERROR: Test file was not created: %s" test-file)
      (kill-emacs 1))
    
    ;; Check file contents
    (with-temp-buffer
      (insert-file-contents test-file)
      (let ((contents (buffer-string)))
        (unless (string-match-p "\\* TODO Test item" contents)
          (message "ERROR: File contents incorrect. Got: %s" contents)
          (kill-emacs 1)))))
  
  ;; Test org-node creation
  (let* ((test-idea '(:title "Test Idea" 
                     :content "Test content for the idea"
                     :category "test"
                     :tags ("tag1" "tag2")))
         (node-id (wrangel--create-org-node-for-idea test-idea)))
    (unless (and node-id (stringp node-id))
      (message "ERROR: Node ID generation failed")
      (kill-emacs 1))
    
    ;; Check if file was created
    (let ((expected-files (directory-files test-zettel-dir nil "\\.org$")))
      (unless expected-files
        (message "ERROR: No org-node files were created in %s" test-zettel-dir)
        (kill-emacs 1))))
  
  (message "✓ File operations test passed"))

(defun test-wrangel-configuration ()
  "Test configuration variables and customization."
  (message "Testing configuration...")
  
  ;; Test that custom variables exist and have correct types
  (unless (and (boundp 'wrangel-todo-directory)
               (stringp wrangel-todo-directory))
    (message "ERROR: wrangel-todo-directory not properly defined")
    (kill-emacs 1))
  
  (unless (and (boundp 'wrangel-org-nodes-directory)
               (stringp wrangel-org-nodes-directory))
    (message "ERROR: wrangel-org-nodes-directory not properly defined")
    (kill-emacs 1))
  
  ;; Skip file mappings test since wrangel-files is no longer used
  ;; Categories are now determined dynamically from directory contents
  
  (message "✓ Configuration test passed"))

(defun test-wrangel-gptel-integration ()
  "Test that gptel integration works without making actual API calls."
  (message "Testing gptel integration...")
  
  ;; Check that gptel functions are available
  (unless (fboundp 'gptel-request)
    (message "ERROR: gptel-request function not available")
    (kill-emacs 1))
  
  ;; Test that we can create a mock request (without callback execution)
  ;; This tests the basic integration without making actual API calls
  (condition-case err
      (let ((gptel-backend nil)) ; Disable actual backend
        ;; This should not fail on function call setup
        (wrangel--extract-from-text-generic 
         wrangel-system-prompt 
         (lambda (response info) 
           (message "Mock callback called")) 
         "test text"))
    (error
     (unless (string-match-p "No gptel backend" (error-message-string err))
       (message "ERROR: Unexpected error in gptel integration: %s" err)
       (kill-emacs 1))))
  
  (message "✓ gptel integration test passed"))

(defun run-all-tests ()
  "Run all wrangel tests."
  (message "Starting wrangel package tests...")
  (message "Test directory: %s" test-temp-dir)
  
  ;; Create test directories
  (make-directory test-org-dir t)
  (make-directory test-zettel-dir t)
  
  ;; Run tests
  (test-wrangel-basic-loading)
  (test-wrangel-helper-functions)
  (test-wrangel-json-parsing)
  (test-wrangel-file-operations)
  (test-wrangel-configuration)
  (test-wrangel-gptel-integration)
  
  (message "")
  (message "All tests passed successfully!")
  (message "")
  (message "Note: These tests verify the package structure and basic functionality.")
  (message "To test LLM integration, you need to:")
  (message "1. Configure gptel with an API key")
  (message "2. Run the interactive commands manually")
  (message "")
  (message "Temporary test files created in: %s" test-temp-dir)
  (message "You can examine the created files or delete the directory when done."))

;; Cleanup function
(defun cleanup-tests ()
  "Clean up test files."
  (when (file-directory-p test-temp-dir)
    (delete-directory test-temp-dir t)
    (message "Cleaned up test directory: %s" test-temp-dir)))

;; Run tests when script is executed
(when noninteractive
  (condition-case err
      (run-all-tests)
    (error
     (message "TEST FAILED: %s" err)
     (cleanup-tests)
     (kill-emacs 1)))
  
  ;; Successful completion
  (cleanup-tests)
  (kill-emacs 0))

(provide 'test-wrangel)

;;; test-wrangel.el ends here
