;;; wrangel.el --- Extract and categorize org todos using gptel.el -*- lexical-binding: t; -*-

;; Copyright (C) 2025

;; Author: Charlie

;;; Commentary:

;; This package provides functionality to extract org-mode todos from buffer text
;; using gptel.el and automatically categorize them into appropriate org files.

;;; Code:

(require 'gptel)
(require 'wrangel-prompts)
(require 'wrangel-utils)
(require 'cl-lib)
(require 'org-id)

(defcustom wrangel-todo-directory "~/org/"
  "Directory path where todo org files should be stored."
  :type 'string
  :group 'wrangel)


(defcustom wrangel-org-nodes-directory "~/org/zettel/"
  "Directory path where org-node files should be stored."
  :type 'string
  :group 'wrangel)

(defcustom wrangel-digest-file "~/org/wrangel-digest.org"
  "File path where digest entries should be stored."
  :type 'string
  :group 'wrangel)

(defun wrangel--process-todos (todos)
  "Process TODOS list and append all to inbox.org with category tags."
  (dolist (todo todos)
    (let* ((text (plist-get todo :text))
           (category (plist-get todo :category)))
      (wrangel--append-to-org-file-generic "inbox.org" 
                                           (lambda (text) (wrangel--org-todo-formatter text category))
                                           text)
      (message "Added todo to inbox.org with tag %s: %s" category text))))

(defun wrangel--create-org-node-for-idea (idea)
  "Create an org-node atomic note for a single IDEA and return the node ID."
  (let* ((title (plist-get idea :title))
         (content (plist-get idea :content))
         (category (or (plist-get idea :category) "general"))
         (tags (plist-get idea :tags))
         (node-id (org-id-new))
         (timestamp (format-time-string "%Y-%m-%d %H:%M"))
         (sanitized-title (replace-regexp-in-string "[^a-zA-Z0-9-]" "-" title))
         (filename (format "%s-%s.org" node-id sanitized-title))
         (file-path (expand-file-name filename wrangel-org-nodes-directory)))
    
    ;; Ensure the org-nodes directory exists
    (wrangel--ensure-directory-exists wrangel-org-nodes-directory)
    
    ;; Create the atomic note file (each idea gets its own file)
    (with-temp-buffer
      ;; Insert the atomic note with org-node structure
      (insert (format "* %s\n" title))
      (insert (format ":PROPERTIES:\n"))
      (insert (format ":ID: %s\n" node-id))
      (insert (format ":CREATED: %s\n" timestamp))
      (insert (format ":CATEGORY: %s\n" category))
      (when tags
        (insert (format ":FILETAGS: %s\n" (mapconcat 'identity tags " "))))
      (insert (format ":END:\n\n"))
      (insert (format "%s\n\n" content))
      
      (write-region (point-min) (point-max) file-path))
    
    ;; Return the node ID for linking
    node-id))

(defun wrangel--process-ideas-as-org-nodes (ideas)
  "Process IDEAS list and create org-node atomic notes, returning list of node IDs."
  (let ((node-ids '()))
    (dolist (idea ideas)
      (let* ((node-id (wrangel--create-org-node-for-idea idea))
             (title (plist-get idea :title)))
        (push (list :id node-id :title title) node-ids)
        (message "Created atomic note: %s" title)))
    (reverse node-ids)))

;;;###autoload
(defun wrangel-todo-from-text (text)
  "Extract todos from TEXT string using gptel.el."
  (wrangel--ensure-system-prompt)
  (wrangel--extract-from-text-generic wrangel-system-prompt 
                                              (wrangel--create-no-save-callback 'todo #'wrangel--parse-todo-json-response) 
                                              text))
;;;###autoload
(defun wrangel-ideas-from-text (text)
  "Extract atomic ideas from TEXT string using gptel.el."
  (wrangel--extract-from-text-generic wrangel-ideas-system-prompt 
                                              (wrangel--create-no-save-callback 'idea #'wrangel--parse-ideas-json-response) 
                                              text))
;;;###autoload
(defun wrangel-tldr-from-text (text)
  "Create TLDR summary from TEXT string using gptel.el."
  (wrangel--extract-from-text-generic wrangel-tldr-system-prompt 
                                              (wrangel--create-no-save-callback 'tldr nil) 
                                              text))

(defvar wrangel--digest-results nil
  "Internal variable to store digest processing results.")

(defun wrangel--digest-callback (response _info step)
  "Callback for digest processing. STEP indicates which command completed."
  (let ((results (or wrangel--digest-results (make-hash-table :test 'equal))))
    (cond
     ((eq step 'tldr)
      (if response
          (puthash 'tldr (string-trim response) results)
        (puthash 'tldr "TLDR generation failed" results)))
     
     ((eq step 'ideas)
      (let* ((ideas (wrangel--parse-ideas-json-response (or response "")))
             (org-node-links (when ideas (wrangel--process-ideas-as-org-nodes ideas))))
        (puthash 'ideas ideas results)
        (puthash 'idea-nodes org-node-links results)))
     
     ((eq step 'todos)
      (let ((todos (wrangel--parse-todo-json-response (or response ""))))
        (puthash 'todos todos results)
        (puthash 'todo-files (if todos '("inbox.org") '()) results))))
    
    (setq wrangel--digest-results results)
    
    ;; Check if all three steps are complete
    (when (and (gethash 'tldr results)
               (gethash 'ideas results)
               (gethash 'todos results))
      (wrangel--write-digest-entry results))))

(defun wrangel--write-digest-entry (results)
  "Write complete digest entry to ramble-digest.org file."
  (let* ((timestamp (format-time-string "%Y-%m-%d %H:%M"))
         (tldr-text (gethash 'tldr results))
         (ideas (gethash 'ideas results))
         (todos (gethash 'todos results))
         (todo-files (gethash 'todo-files results))
         (original-text (gethash 'original-text results))
         (digest-file (expand-file-name wrangel-digest-file)))
    
    ;; Ensure the digest directory exists
    (let ((digest-dir (file-name-directory digest-file)))
      (wrangel--ensure-directory-exists digest-dir))
    
    (with-temp-buffer
      (when (file-exists-p digest-file)
        (insert-file-contents digest-file))
      (goto-char (point-max))
      (unless (bolp) (insert "\n"))
      
      ;; Write the digest entry
      (insert (format "* %s\n" timestamp))
      (insert "** TLDR\n")
      (insert (format "%s\n" tldr-text))
      (insert "** Content\n")
      (insert (format "%s\n" (or original-text "Original text not captured")))
      (insert "** Atomic Notes\n")
      (let ((idea-nodes (gethash 'idea-nodes results)))
        (if idea-nodes
            (progn
              (insert (format "Generated %d atomic zettelkasten notes:\n" (length idea-nodes)))
              (dolist (node idea-nodes)
                (let ((node-id (plist-get node :id))
                      (title (plist-get node :title)))
                  (insert (format "- [[id:%s][%s]]\n" node-id title)))))
          (insert "No atomic notes created\n")))
      (insert "** TODOs\n")
      (if todos
          (progn
            (insert (format "Generated %d todos in the following files:\n" (length todos)))
            (dolist (file (delete-dups (or todo-files '())))
              (insert (format "- [[file:%s][%s]]\n" file file))))
        (insert "No todos extracted\n"))
      
      (write-region (point-min) (point-max) digest-file))
    
    ;; Clear results and notify user
    (setq wrangel--digest-results nil)
    (message "Digest entry written to %s with %d ideas and %d todos" 
             digest-file 
             (length (or ideas '())) 
             (length (or todos '())))))

;;;###autoload
(defun wrangel-digest-from-text (text)
  "Create a complete digest entry from TEXT by running tldr, ideas, and
todo extraction.
The results are combined into a single org entry in wrangel-digest.org
with links to generated files."
  (if (not (wrangel--validate-text-content text))
      (message "No text provided for digest")
    (progn
      ;; Store original text for the digest entry
      (setq wrangel--digest-results (make-hash-table :test 'equal))
      (puthash 'original-text text wrangel--digest-results)
      
      ;; Start all three extractions
      (gptel-request text
        :system wrangel-tldr-system-prompt
        :callback (lambda (response info)
                    (wrangel--digest-callback response info 'tldr)))
      
      (gptel-request text
        :system wrangel-ideas-system-prompt
        :callback (lambda (response info)
                    (wrangel--digest-callback response info 'ideas)))
      
      (wrangel--ensure-system-prompt)
      (gptel-request text
        :system wrangel-system-prompt
        :callback (lambda (response info)
                    ;; Process todos first to create files
                    (let ((todos (wrangel--parse-todo-json-response (or response ""))))
                      (when todos
                        (wrangel--process-todos todos)))
                    ;; Then handle digest callback
                    (wrangel--digest-callback response info 'todos)))
      
      (message "Starting digest processing for text (%d characters)..." (length text)))))

;;;###autoload
(defun wrangel-digest-from-buffer (&optional buffer)
  "Create a complete digest entry from BUFFER (or current buffer)."
  (interactive)
  (let* ((source-buffer (or buffer (current-buffer)))
         (text-content (with-current-buffer source-buffer
                         (buffer-substring-no-properties (point-min) (point-max)))))
    (wrangel-digest-from-text text-content)))

;;;###autoload
(defun wrangel-digest-from-region (start end)
  "Create a complete digest entry from region between START and END."
  (interactive "r")
  (if (not (use-region-p))
      (message "No region selected")
    (let ((text-content (buffer-substring-no-properties start end)))
      (wrangel-digest-from-text text-content))))

;;; Email Processing (Notmuch Integration)

(defcustom wrangel-kindle-sender "do-not-reply@kindle.com"
  "Email address that sends Kindle Scribe notifications."
  :type 'string
  :group 'wrangel)

(defcustom wrangel-kindle-tag "kindle-scribe"
  "Tag to apply to Kindle Scribe emails."
  :type 'string
  :group 'wrangel)

(defcustom wrangel-kindle-processed-tag "wrangel-processed"
  "Tag to apply to successfully processed Kindle emails."
  :type 'string
  :group 'wrangel)

(defcustom wrangel-kindle-remove-tag-after-processing t
  "Whether to remove kindle-scribe tag after successful processing.
When non-nil, removes the kindle-scribe tag and adds wrangel-processed tag.
When nil, just adds the wrangel-processed tag without removing the original."
  :type 'boolean
  :group 'wrangel)

(defcustom wrangel-kindle-download-link-text "HERE IS THE TEXT"
  "Text to search for in Kindle emails that contains the download link.
This text should be the visible link text in the email."
  :type 'string
  :group 'wrangel)

(defcustom wrangel-kindle-download-timeout 30
  "Timeout in seconds for downloading text files from Kindle emails."
  :type 'number
  :group 'wrangel)

(declare-function notmuch-call-notmuch-sexp "notmuch")
(declare-function notmuch-call-notmuch-process "notmuch")

(defun wrangel-notmuch-available-p ()
  "Check if notmuch is available for email processing."
  (and (featurep 'notmuch)
       (executable-find "notmuch")))

(defun wrangel--extract-text-from-message-part (part)
  "Recursively extract text content from a notmuch message PART structure."
  (let ((content-type (cdr (assq 'content-type part)))
        (content (cdr (assq 'content part)))
        (parts (cdr (assq 'content part))))
    (cond
     ;; If it's plain text, return the content
     ((and content-type (string-match "^text/plain" content-type))
      (if (stringp content) content ""))
     
     ;; If it's multipart, recursively process parts
     ((and content-type (string-match "^multipart/" content-type) parts)
      (mapconcat (lambda (subpart)
                   (wrangel--extract-text-from-message-part subpart))
                 parts "\n"))
     
     ;; If parts is a list, process each part
     ((listp parts)
      (mapconcat (lambda (subpart)
                   (wrangel--extract-text-from-message-part subpart))
                 parts "\n"))
     
     ;; Default case
     (t ""))))

(defun wrangel--get-message-body (message-id)
  "Extract the body text from a notmuch message by MESSAGE-ID.
Returns the plain text body content."
  (condition-case err
      (let* ((message-data (notmuch-call-notmuch-sexp
                           "show"
                           "--format=sexp"
                           "--decrypt=false"
                           "--include-html=false"
                           message-id))
             (message-part (car message-data))
             (thread-part (cdr (assq 'body message-part))))
        (wrangel--extract-text-from-message-part thread-part))
    (error
     (message "Error extracting message body: %s" (error-message-string err))
     nil)))

(defun wrangel--get-message-html (message-id)
  "Extract the HTML content from a notmuch message by MESSAGE-ID.
Returns the HTML content which may contain URLs."
  (condition-case err
      (let* ((message-data (notmuch-call-notmuch-sexp
                           "show"
                           "--format=sexp"
                           "--decrypt=false"
                           "--include-html=true"
                           message-id))
             (message-part (car message-data))
             (thread-part (cdr (assq 'body message-part))))
        (wrangel--extract-html-from-message-part thread-part))
    (error
     (message "Error extracting message HTML: %s" (error-message-string err))
     nil)))

(defun wrangel--extract-html-from-message-part (part)
  "Recursively extract HTML content from a notmuch message PART structure."
  (let ((content-type (cdr (assq 'content-type part)))
        (content (cdr (assq 'content part)))
        (parts (cdr (assq 'content part))))
    (cond
     ;; If it's HTML, return the content
     ((and content-type (string-match "^text/html" content-type))
      (if (stringp content) content ""))
     
     ;; If it's multipart, recursively process parts
     ((and content-type (string-match "^multipart/" content-type) parts)
      (mapconcat (lambda (subpart)
                   (wrangel--extract-html-from-message-part subpart))
                 parts "\n"))
     
     ;; If parts is a list, process each part
     ((listp parts)
      (mapconcat (lambda (subpart)
                   (wrangel--extract-html-from-message-part subpart))
                 parts "\n"))
     
     ;; Default case
     (t ""))))

(defun wrangel--find-download-url-in-text (text link-text)
  "Find URL associated with LINK-TEXT in TEXT.
Searches for URLs near the link text in both plain text and HTML formats."
  (let ((url nil))
    ;; First try to find URL in HTML-style links
    (when (string-match (format "<a[^>]+href=[\"']\\([^\"']+\\)[\"'][^>]*>[^<]*%s[^<]*</a>"
                               (regexp-quote link-text))
                       text)
      (setq url (match-string 1 text)))
    
    ;; If not found, try to find URL patterns near the link text
    (unless url
      (when (string-match (format "%s[^a-zA-Z]*\\(https?://[^ \t\n\r<>\"']+\\)"
                                 (regexp-quote link-text))
                         text)
        (setq url (match-string 1 text))))
    
    ;; Clean up URL if found
    (when url
      (setq url (string-trim url))
      ;; Remove any trailing punctuation or HTML entities
      (setq url (replace-regexp-in-string "[.,;)>]+$" "" url))
      (setq url (replace-regexp-in-string "&amp;" "&" url)))
    
    url))

(defun wrangel--download-text-from-url (url)
  "Download text content from URL and return as string.
Uses curl to download with timeout."
  (condition-case err
      (with-temp-buffer
        (let ((exit-code (call-process "curl" nil t nil
                                      "-s" "-L" "-f"
                                      "--max-time" (number-to-string wrangel-kindle-download-timeout)
                                      "--user-agent" "wrangel-emacs/1.0"
                                      url)))
          (if (= exit-code 0)
              (buffer-substring-no-properties (point-min) (point-max))
            (error "Curl failed with exit code %d" exit-code))))
    (error
     (message "Error downloading from URL %s: %s" url (error-message-string err))
     nil)))

(defun wrangel--process-kindle-email-with-download (message-id)
  "Process a Kindle email by finding and downloading linked text content.
Returns t if successful, nil if failed."
  (let* ((html-body (wrangel--get-message-html message-id))
         (text-body (wrangel--get-message-body message-id))
         (combined-content (concat (or html-body "") "\n" (or text-body "")))
         (download-url (wrangel--find-download-url-in-text 
                       combined-content 
                       wrangel-kindle-download-link-text)))
    
    (cond
     ;; If we found a download URL, use it
     (download-url
      (message "Found download URL in email %s: %s" message-id download-url)
      (let ((downloaded-text (wrangel--download-text-from-url download-url)))
        (if downloaded-text
            (progn
              (message "Downloaded %d characters from %s" (length downloaded-text) download-url)
              (wrangel-digest-from-text downloaded-text)
              t)
          (message "Failed to download from %s, falling back to email body" download-url)
          ;; Fall back to processing email body
          (when (and text-body (not (string-empty-p (string-trim text-body))))
            (wrangel-digest-from-text text-body)
            t))))
     
     ;; No download URL found, process email body directly
     ((and text-body (not (string-empty-p (string-trim text-body))))
      (message "No download link found in email %s, processing email body" message-id)
      (wrangel-digest-from-text text-body)
      t)
     
     ;; No content to process
     (t
      (message "No processable content found in email %s" message-id)
      nil))))

(defun wrangel--setup-kindle-tagging ()
  "Set up automatic tagging for Kindle Scribe emails."
  (when (not (wrangel-notmuch-available-p))
    (user-error "Notmuch is not available. Install and configure notmuch first"))
  
  ;; Tag any existing emails
  (condition-case err
      (progn
        (notmuch-call-notmuch-process
         "tag"
         (format "+%s" wrangel-kindle-tag)
         "--"
         (format "from:%s" wrangel-kindle-sender))
        (message "Tagged existing Kindle emails with %s" wrangel-kindle-tag))
    (error
     (message "Error tagging existing Kindle emails: %s" (error-message-string err))))
  
  ;; Provide setup instructions
  (message "Add this to your .notmuch-config [hooks] section:")
  (message "post_new=notmuch tag +%s -- from:%s" wrangel-kindle-tag wrangel-kindle-sender))

;;;###autoload
(defun wrangel-kindle-setup ()
  "Set up Kindle Scribe email processing with wrangel."
  (interactive)
  (if (not (wrangel-notmuch-available-p))
      (message "Notmuch not available. Install notmuch and add (require 'notmuch) to your config")
    (wrangel--setup-kindle-tagging)
    (message "Kindle setup complete! Use wrangel-kindle-process to process emails")))

;;;###autoload  
(defun wrangel-kindle-process (&optional days-back)
  "Process Kindle Scribe emails through wrangel extraction.
If DAYS-BACK is specified, only process emails from the last N days."
  (interactive "P")
  (if (not (wrangel-notmuch-available-p))
      (message "Notmuch not available. Run M-x wrangel-kindle-setup first")
    
    (let* ((days (if days-back (prefix-numeric-value days-back) nil))
           (base-query (format "tag:%s AND NOT tag:%s" 
                              wrangel-kindle-tag 
                              wrangel-kindle-processed-tag))
           (query (if days
                      (format "%s AND date:%dd.." base-query days)
                    base-query)))
           (message-ids (condition-case err
                            (notmuch-call-notmuch-sexp
                             "search"
                             "--format=sexp"
                             "--output=messages"
                             query)
                          (error
                           (message "Error querying notmuch: %s" (error-message-string err))
                           nil)))
           (processed-count 0))
      
      (if (not message-ids)
          (message "No Kindle Scribe emails found%s"
                   (if days (format " in last %d days" days) ""))
        
        (dolist (msg-id message-ids)
          (condition-case err
              (progn
                (message "Processing Kindle email: %s" msg-id)
                ;; Try to process with download, fall back to email body
                (let ((success (wrangel--process-kindle-email-with-download msg-id)))
                  (when success
                    ;; Tag email as processed
                    (let ((tag-args (list "tag")))
                      (when wrangel-kindle-remove-tag-after-processing
                        (push (format "-%s" wrangel-kindle-tag) tag-args))
                      (push (format "+%s" wrangel-kindle-processed-tag) tag-args)
                      (push msg-id tag-args)
                      (apply #'notmuch-call-notmuch-process (reverse tag-args)))
                    (setq processed-count (1+ processed-count)))))
            (error
             (message "Error processing email %s: %s" 
                     msg-id (error-message-string err))))))
        
        (message "Processed %d Kindle Scribe emails through wrangel" processed-count)))

;;;###autoload
(defun wrangel-kindle-process-recent ()
  "Process Kindle Scribe emails from the last 7 days."
  (interactive)
  (wrangel-kindle-process 7))

;;;###autoload
(defun wrangel-kindle-process-today ()
  "Process Kindle Scribe emails from today."
  (interactive)
  (wrangel-kindle-process 1))

;;;###autoload
(defun wrangel-kindle-list (&optional show-processed)
  "List Kindle Scribe emails available for processing.
With prefix argument SHOW-PROCESSED, also show already processed emails."
  (interactive "P")
  (if (not (wrangel-notmuch-available-p))
      (message "Notmuch not available. Run M-x wrangel-kindle-setup first")
    
    (condition-case err
        (let* ((query (if show-processed
                         (format "tag:%s" wrangel-kindle-tag)
                       (format "tag:%s AND NOT tag:%s" 
                              wrangel-kindle-tag 
                              wrangel-kindle-processed-tag)))
               (message-ids (notmuch-call-notmuch-sexp
                            "search"
                            "--format=sexp"
                            "--output=summary"
                            query)))
          (if (not message-ids)
              (message "No Kindle Scribe emails found%s"
                       (if show-processed "" " (unprocessed)"))
            (message "Found %d Kindle Scribe emails%s:" 
                     (length message-ids)
                     (if show-processed " (including processed)" " (unprocessed)"))
            (dolist (msg message-ids)
              (let ((subject (cdr (assq 'subject msg)))
                    (date (cdr (assq 'date_relative msg)))
                    (authors (cdr (assq 'authors msg)))
                    (tags (cdr (assq 'tags msg))))
                (message "  %s - %s (%s) %s" 
                         date subject authors
                         (if (member wrangel-kindle-processed-tag tags) "[PROCESSED]" "[NEW]"))))))
      (error
       (message "Error listing Kindle emails: %s" (error-message-string err))))))

;;;###autoload
(defun wrangel-kindle-show-download-urls (&optional message-id)
  "Show download URLs found in Kindle emails.
With MESSAGE-ID, show URL for specific email. Otherwise show URLs for all unprocessed emails."
  (interactive)
  (if (not (wrangel-notmuch-available-p))
      (message "Notmuch not available. Run M-x wrangel-kindle-setup first")
    
    (let ((message-ids (if message-id
                          (list message-id)
                        (condition-case err
                            (notmuch-call-notmuch-sexp
                             "search"
                             "--format=sexp"
                             "--output=messages"
                             (format "tag:%s AND NOT tag:%s" 
                                    wrangel-kindle-tag 
                                    wrangel-kindle-processed-tag))
                          (error
                           (message "Error querying emails: %s" (error-message-string err))
                           nil)))))
      
      (if (not message-ids)
          (message "No Kindle emails found")
        
        (message "Searching for download links with text: '%s'" wrangel-kindle-download-link-text)
        (dolist (msg-id message-ids)
          (let* ((html-body (wrangel--get-message-html msg-id))
                 (text-body (wrangel--get-message-body msg-id))
                 (combined-content (concat (or html-body "") "\n" (or text-body "")))
                 (download-url (wrangel--find-download-url-in-text 
                               combined-content 
                               wrangel-kindle-download-link-text)))
            (if download-url
                (message "  %s: %s" msg-id download-url)
              (message "  %s: No download link found" msg-id))))))))

;;;###autoload
(defun wrangel-kindle-test-download (url)
  "Test downloading and processing text from a URL.
Useful for testing the download functionality."
  (interactive "sURL to test: ")
  (let ((downloaded-text (wrangel--download-text-from-url url)))
    (if downloaded-text
        (progn
          (message "Downloaded %d characters from %s" (length downloaded-text) url)
          (when (yes-or-no-p "Process downloaded content with wrangel? ")
            (wrangel-digest-from-text downloaded-text)))
      (message "Failed to download from %s" url))))

;;;###autoload
(defun wrangel-kindle-reprocess (&optional days-back)
  "Reprocess already processed Kindle Scribe emails.
If DAYS-BACK is specified, only reprocess emails from the last N days.
This removes the processed tag and reprocesses the emails."
  (interactive "P")
  (if (not (wrangel-notmuch-available-p))
      (message "Notmuch not available. Run M-x wrangel-kindle-setup first")
    
    (let* ((days (if days-back (prefix-numeric-value days-back) nil))
           (base-query (format "tag:%s AND tag:%s" 
                              wrangel-kindle-tag 
                              wrangel-kindle-processed-tag))
           (query (if days
                      (format "%s AND date:%dd.." base-query days)
                    base-query))
           (message-ids (condition-case err
                            (notmuch-call-notmuch-sexp
                             "search"
                             "--format=sexp"
                             "--output=messages"
                             query)
                          (error
                           (message "Error querying processed emails: %s" (error-message-string err))
                           nil))))
      
      (if (not message-ids)
          (message "No processed Kindle Scribe emails found%s"
                   (if days (format " in last %d days" days) ""))
        
        (when (yes-or-no-p (format "Reprocess %d Kindle emails? " (length message-ids)))
          ;; Remove processed tags first
          (apply #'notmuch-call-notmuch-process
                 "tag"
                 (format "-%s" wrangel-kindle-processed-tag)
                 message-ids)
          (message "Removed processed tags, now reprocessing...")
          ;; Now process them normally
          (wrangel-kindle-process days-back))))))

(provide 'wrangel)

;;; wrangel.el ends here
