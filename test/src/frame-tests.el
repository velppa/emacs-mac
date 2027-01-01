;;; frame-tests.el --- Tests for frame.c  -*- lexical-binding: t -*-

;; Copyright (C) 2027 Free Software Foundation, Inc.

;; This file is part of GNU Emacs.

;; GNU Emacs is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; GNU Emacs is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with GNU Emacs.  If not, see <https://www.gnu.org/licenses/>.

;;; Code:

(require 'ert)

(ert-deftest frame-tests-set-every-parameter ()
  "Setting any known frame parameter to its own value is safe."
  (skip-unless (display-graphic-p))
  (let ((frame (make-frame))
        (params nil))
    (unwind-protect
        (progn
          (mapatoms (lambda (symbol)
                      (when (get symbol 'x-frame-parameter)
                        (push symbol params))))
          (should (memq 'buried-buffer-list params))
          (dolist (param (remq 'parent-frame params))
            (modify-frame-parameters
             frame (list (cons param (frame-parameter frame param)))))
          (should (frame-live-p frame)))
      (delete-frame frame))))

(provide 'frame-tests)

;;; frame-tests.el ends here
