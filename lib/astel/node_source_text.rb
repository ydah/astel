# frozen_string_literal: true

require 'prism'

module Astel
  module NodeSourceText
    refine Prism::Node do
      def source_text
        location.slice
      end
    end
  end
end
