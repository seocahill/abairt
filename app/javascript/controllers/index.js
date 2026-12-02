// Import and register all your controllers from the importmap under controllers/*

import { application } from "controllers/application"

// Lazy load controllers as they appear in the DOM, so a page only fetches the
// controllers it uses (#210). They are not preloaded in config/importmap.rb,
// except the listening-path ones (ApplicationHelper#listening_controller_preload_tags).
import { lazyLoadControllersFrom } from "@hotwired/stimulus-loading"
lazyLoadControllersFrom("controllers", application)
