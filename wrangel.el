;;; wrangel.el --- Extract and categorize org todos using gptel.el -*- lexical-binding: t; -*-

;; Copyright (C) 2025 Charlie Hart

;; Author: Charlie Hart <312927342+charliejhart@users.noreply.github.com>
;; Maintainer: Charlie Hart <312927342+charliejhart@users.noreply.github.com>
;; Version: 1.0.0
;; Package-Requires: ((emacs "27.1") (gptel "0.9.0"))
;; Keywords: org, todo, llm, gptel
;; Homepage: https://github.com/charliejhart/wrangel

;;; Commentary:

;; Extract todos, ideas, and summaries from text using LLMs via gptel.el.

;;; Code:

(require 'gptel)
(require 'json)
(require 'org-id)

;;; Customization

(defgroup wrangel nil
  "Extract and categorize org todos using LLMs."
  :group 'org
  :prefix "wrangel-"
  :version "1.0.0"
  :link '(url-link :tag "Homepage" "https://github.com/charliejhart/wrangel"))

(defcustom wrangel-todo-directory "~/org/"
  "Directory path where todo org files should be stored."
  :type 'directory
  :group 'wrangel
  :safe #'stringp)

(defcustom wrangel-org-nodes-directory "~/org/zettel/"
  "Directory path where org-node files should be stored."
  :type 'directory
  :group 'wrangel
  :safe #'stringp)

(defcustom wrangel-digest-file "~/org/wrangel-digest.org"
  "File path where digest entries should be stored."
  :type 'file
  :group 'wrangel
  :safe #'stringp)

(defcustom wrangel-truncate-length 60
  "Maximum length for truncated messages in output."
  :type 'integer
  :group 'wrangel
  :safe #'integerp)

;;; System Prompts

(defun wrangel--todo-system-prompt ()
  "Generate system prompt for todo extraction."
  (let ((categories (ignore-errors
                      (mapcar #'file-name-sans-extension
                              (directory-files wrangel-todo-directory nil "\\.org$")))))
    (format "Extract actionable todos as JSON. Categorize into: %s

{\"todos\": [{\"text\": \"TODO Task description\", \"category\": \"inbox\"}]}

Rules: Start with 'TODO ', use category 'inbox' if unsure."
            (if categories (mapconcat #'identity categories ", ") "inbox"))))

(defconst wrangel-ideas-system-prompt
  "Extract atomic ideas as JSON. Each idea should be self-contained and reusable.

{\"ideas\": [{\"title\": \"Concept Title\", \"content\": \"Detailed explanation\", \"category\": \"general\", \"tags\": [\"tag1\", \"tag2\"]}]}

Rules: One insight per idea, 50-300 words, include enough context to stand alone."
  "System prompt for atomic ideas extraction.")

(defconst wrangel-tldr-system-prompt
  "Create a concise TLDR summary. Return plain text only, no JSON formatting."
  "System prompt for TLDR summaries.")

;;; Utility Functions

(defun wrangel--log-error (operation error-data &optional details)
  "Log error message for OPERATION with ERROR-DATA and optional DETAILS."
  (let ((msg (format "Wrangel %s failed: %s" operation error-data)))
    (when details
      (setq msg (format "%s (%s)" msg details)))
    (message "%s" msg)
    (when (boundp 'warning-minimum-level)
      (display-warning 'wrangel msg :error))))

(defun wrangel--ensure-directory (dir)
  "Ensure DIR exists, return t on success, nil on failure."
  (condition-case err
      (progn
        (unless (file-directory-p dir)
          (make-directory dir t))
        t)
    (error
     (wrangel--log-error "directory creation" 
                         (error-message-string err)
                         (format "path: %s" dir))
     nil)))

(defun wrangel--append-to-file (file content)
  "Append CONTENT to FILE, creating directories as needed.
Return t on success, nil on failure."
  (condition-case err
      (let ((dir (file-name-directory file)))
        (unless (wrangel--ensure-directory dir)
          (error "Failed to create directory: %s" dir))
        
        ;; Check if we can write to the directory
        (unless (file-writable-p dir)
          (error "Directory not writable: %s" dir))
        
        ;; Check if existing file is writable
        (when (and (file-exists-p file) (not (file-writable-p file)))
          (error "File not writable: %s" file))
        
        (with-temp-buffer
          (when (file-exists-p file)
            (condition-case read-err
                (insert-file-contents file)
              (error
               (error "Failed to read existing file: %s" (error-message-string read-err)))))
          
          (goto-char (point-max))
          (unless (bolp) (insert "\n"))
          (insert content)
          
          (condition-case write-err
              (write-region (point-min) (point-max) file)
            (error
             (error "Failed to write file: %s" (error-message-string write-err)))))
        
        t)
    (error
     (wrangel--log-error "file append" 
                         (error-message-string err)
                         (format "file: %s, content-length: %d" file (length content)))
     nil)))

(defun wrangel--parse-json (response key)
  "Parse JSON RESPONSE and extract KEY.
Return the extracted data on success, nil on failure."
  (condition-case err
      (when (and response (not (string-empty-p (string-trim response))))
        (let ((parsed (json-parse-string response :object-type 'plist)))
          (plist-get parsed key)))
    (json-parse-error
     (wrangel--log-error "JSON parsing" 
                         "Invalid JSON format"
                         (format "response: %s" (wrangel--truncate-string response 100)))
     nil)
    (error
     (wrangel--log-error "JSON parsing" 
                         (error-message-string err)
                         (format "key: %s" key))
     nil)))

(defun wrangel--truncate-string (str max-length)
  "Truncate STR to MAX-LENGTH characters, adding ellipsis if needed."
  (if (> (length str) max-length)
      (concat (substring str 0 (- max-length 3)) "...")
    str))


;;; Core Processing Functions

(defun wrangel--save-todos (todos)
  "Save TODOS to inbox.org."
  (when todos
    (let ((content (mapconcat
                    (lambda (todo)
                      (let ((text (plist-get todo :text))
                            (category (plist-get todo :category)))
                        (format "* %s :ai:%s:\n" text (or category "inbox"))))
                    todos "")))
      (wrangel--append-to-file (expand-file-name "inbox.org" wrangel-todo-directory) content)
      (message "Saved %d todos to inbox.org" (length todos)))))

(defun wrangel--save-idea (idea)
  "Save single IDEA as org-node file, return node ID."
  (let* ((title (plist-get idea :title))
         (content (plist-get idea :content))
         (category (or (plist-get idea :category) "general"))
         (tags (plist-get idea :tags))
         (node-id (org-id-new))
         (filename (format "%s.org" node-id))
         (file-path (expand-file-name filename wrangel-org-nodes-directory))
         (file-content (concat
                        (format "* %s\n:PROPERTIES:\n:ID: %s\n:CREATED: %s\n:CATEGORY: %s\n"
                                title node-id (format-time-string "%Y-%m-%d %H:%M") category)
                        (when tags (format ":FILETAGS: %s\n" (mapconcat #'identity tags " ")))
                        ":END:\n\n" content "\n")))
    (wrangel--append-to-file file-path file-content)
    (list :id node-id :title title)))

(defun wrangel--save-ideas (ideas)
  "Save IDEAS as org-node files, return list of node info."
  (when ideas
    (let ((nodes (mapcar #'wrangel--save-idea ideas)))
      (message "Saved %d ideas as org-nodes" (length ideas))
      nodes)))

;;; Digest Processing

(defvar wrangel--digest-data nil
  "Temporary storage for digest processing.")

(defun wrangel--write-digest (original-text tldr ideas todos nodes)
  "Write digest entry with all components."
  (let* ((timestamp (format-time-string "%Y-%m-%d %H:%M"))
         (content (concat
                   (format "* %s\n** TLDR\n%s\n** Content\n%s\n** Atomic Notes\n"
                           timestamp (or tldr "No TLDR generated") original-text)
                   (if nodes
                       (concat (format "Generated %d atomic notes:\n" (length nodes))
                               (mapconcat (lambda (node)
                                            (format "- [[id:%s][%s]]"
                                                    (plist-get node :id)
                                                    (plist-get node :title)))
                                          nodes "\n") "\n")
                     "No atomic notes created\n")
                   "** TODOs\n"
                   (if todos
                       (format "Generated %d todos in inbox.org\n" (length todos))
                     "No todos extracted\n"))))
    (wrangel--append-to-file wrangel-digest-file content)
    (message "Digest complete: %d ideas, %d todos" (length ideas) (length todos))))

(defun wrangel--digest-chain (text)
  "Process digest in sequence: TLDR -> Ideas -> Todos -> Write."
  (setq wrangel--digest-data (list :text text))
  (gptel-request text
    :system wrangel-tldr-system-prompt
    :callback (lambda (response _info)
                (setq wrangel--digest-data (plist-put wrangel--digest-data :tldr (string-trim (or response ""))))
                (gptel-request text
                  :system wrangel-ideas-system-prompt
                  :callback (lambda (response _info)
                              (let* ((ideas (wrangel--parse-json (or response "") :ideas))
                                     (nodes (wrangel--save-ideas ideas)))
                                (setq wrangel--digest-data (plist-put wrangel--digest-data :ideas ideas))
                                (setq wrangel--digest-data (plist-put wrangel--digest-data :nodes nodes))
                                (gptel-request text
                                  :system (wrangel--todo-system-prompt)
                                  :callback (lambda (response _info)
                                              (let ((todos (wrangel--parse-json (or response "") :todos)))
                                                (wrangel--save-todos todos)
                                                (wrangel--write-digest
                                                 (plist-get wrangel--digest-data :text)
                                                 (plist-get wrangel--digest-data :tldr)
                                                 (plist-get wrangel--digest-data :ideas)
                                                 todos
                                                 (plist-get wrangel--digest-data :nodes))
                                                (setq wrangel--digest-data nil))))))))))

;;; Public API

;;;###autoload
(defun wrangel-todo-from-text (text)
  "Extract todos from TEXT."
  (interactive "sTodo extraction text: ")
  (when (and text (not (string-empty-p (string-trim text))))
    (gptel-request text
      :system (wrangel--todo-system-prompt)
      :callback (lambda (response _info)
                  (let ((todos (wrangel--parse-json (or response "") :todos)))
                    (if todos
                        (progn
                          (message "Extracted %d todos:" (length todos))
                          (dolist (todo todos)
                            (message "- [%s] %s" 
                                     (plist-get todo :category)
                                     (plist-get todo :text))))
                      (message "No todos found")))))))

;;;###autoload
(defun wrangel-ideas-from-text (text)
  "Extract ideas from TEXT."
  (interactive "sIdeas extraction text: ")
  (when (and text (not (string-empty-p (string-trim text))))
    (gptel-request text
      :system wrangel-ideas-system-prompt
      :callback (lambda (response _info)
                  (let ((ideas (wrangel--parse-json (or response "") :ideas)))
                    (if ideas
                        (progn
                          (message "Extracted %d ideas:" (length ideas))
                          (dolist (idea ideas)
                            (message "- [%s] %s" 
                                     (plist-get idea :category)
                                     (plist-get idea :title))))
                      (message "No ideas found")))))))

;;;###autoload
(defun wrangel-tldr-from-text (text)
  "Create TLDR from TEXT."
  (interactive "sTLDR text: ")
  (when (and text (not (string-empty-p (string-trim text))))
    (gptel-request text
      :system wrangel-tldr-system-prompt
      :callback (lambda (response _info)
                  (if response
                      (message "TLDR: %s" (string-trim response))
                    (message "No TLDR generated"))))))

;;;###autoload
(defun wrangel-digest-from-text (text)
  "Create complete digest from TEXT."
  (interactive "sDigest text: ")
  (when (and text (not (string-empty-p (string-trim text))))
    (message "Starting digest for %d characters..." (length text))
    (wrangel--digest-chain text)))

;;;###autoload
(defun wrangel-digest-from-buffer (&optional buffer)
  "Create digest from BUFFER content."
  (interactive)
  (let ((text (with-current-buffer (or buffer (current-buffer))
                (buffer-substring-no-properties (point-min) (point-max)))))
    (wrangel-digest-from-text text)))

;;;###autoload
(defun wrangel-digest-from-region (start end)
  "Create digest from region."
  (interactive "r")
  (if (use-region-p)
      (wrangel-digest-from-text (buffer-substring-no-properties start end))
    (message "No region selected")))

(provide 'wrangel)

;;; wrangel.el ends here
