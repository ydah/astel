# frozen_string_literal: true

module Astel
  module NodeType
    module_function

    def from_class_name(name)
      name.gsub(/([A-Z]+)([A-Z][a-z])/, '\\1_\\2')
          .gsub(/([a-z\d])([A-Z])/, '\\1_\\2')
          .downcase
          .to_sym
    end
  end
end
