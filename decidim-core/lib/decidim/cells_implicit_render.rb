# frozen_string_literal: true

require "cell"

module Decidim
  # cells 4.1 finds the state of an implicit `render` (or of `render(partial: ...)`)
  # by matching the backtrace text of the caller: "in `show'" on Ruby 3.0, and
  # "in 'Decidim::CardMCell#show'" on Ruby 3.4 since cells 4.1.8. On Ruby 3.4 a
  # frame without a class name, such as "block (2 levels) in <class:Engine>"
  # (the :upcoming_meeting_for_card view hook), matches none of them, and the
  # card raises NoMethodError (undefined method 'captures' for nil). This reads
  # the caller with Thread::Backtrace::Location, and returns what cells returned
  # on Ruby 3.0: the method name, or "block", "rescue" or "ensure" for those frames.
  module CellsImplicitRender
    private

    def state_for_implicit_render(_options)
      location = caller_locations(3, 1).first
      location.label[/\A(block|rescue|ensure)\b/] || location.base_label[/\w+/]
    end
  end
end

Cell::ViewModel.prepend(Decidim::CellsImplicitRender) if RUBY_VERSION >= "3.4"
