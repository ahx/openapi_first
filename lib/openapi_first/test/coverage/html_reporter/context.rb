# frozen_string_literal: true

require 'erb'

module OpenapiFirst
  module Test
    module Coverage
      class HtmlReporter
        # Provides the binding and helper methods for the ERB template.
        # @api private
        class Context
          NO_REQUESTS_WARNING =
            'API Coverage did not detect any API requests for the registered ' \
            'API descriptions. Make sure to observe your application using OpenapiFirst::Test.'

          attr_reader :coverage, :plans, :verbose, :generated_at,
                      :skipped_requests_count, :skipped_responses_count

          def initialize(coverage_result, verbose, generated_at: Time.now)
            @coverage = coverage_result.coverage
            @plans = coverage_result.plans
            @skipped_requests_count = coverage_result.skipped_requests_count
            @skipped_responses_count = coverage_result.skipped_responses_count
            @verbose = verbose
            @generated_at = generated_at.strftime('%Y-%m-%d %H:%M:%S %z')
          end

          # Helper for ERB rendering only — exposes this context's binding so the
          # template can resolve helper methods and instance state.
          def get_binding # rubocop:disable Naming/AccessorMethodName
            binding
          end

          def any_skipped?
            skipped_requests_count.positive? || skipped_responses_count.positive?
          end

          def visible_routes(plan)
            plan.routes
          end

          def any_request_made?(route)
            route.requests.any?(&:requested?)
          end

          def route_status(route)
            return :skipped if route.skipped?
            return :request_problem if route.tracked_requests.none?(&:finished?)
            return :problem if uncovered_responses?(route) || uncovered_query_parameters?(route)

            :ok
          end

          def route_problems_summary(route)
            parts = []
            parts << "#{uncovered_responses_count(route)} response(s)" if uncovered_responses?(route)
            parts << "#{uncovered_query_parameters_count(route)} query param(s)" if uncovered_query_parameters?(route)
            "#{parts.join(', ')} not covered"
          end

          def open_query_parameters?(route)
            route.query_parameter_coverage && route.tracked_query_parameters.any? { !_1.finished? }
          end

          def open_responses?(route)
            route.tracked_responses.any? { !_1.finished? }
          end

          def route_class(route)
            return 'is-skipped' if route.skipped?

            route.finished? ? 'is-covered' : 'is-uncovered'
          end

          def uncovered_responses_count(route)
            route.tracked_responses.count { |r| !r.finished? }
          end

          def covered_responses_count(route)
            route.tracked_responses.count(&:finished?)
          end

          def uncovered_query_parameters_count(route)
            route.tracked_query_parameters.count { |p| !p.finished? }
          end

          def covered_query_parameters_count(route)
            route.tracked_query_parameters.count(&:finished?)
          end

          def request_items(route)
            return route.requests if route.skipped?
            return [] unless any_request_made?(route) && route.requests.any?(&:content_type)

            route.requests
          end

          def response_items(route)
            route.responses
          end

          def query_parameter_items(route)
            route.query_parameters
          end

          def h(text)
            ERB::Util.html_escape(text)
          end

          def explain_unfinished_request(request)
            return 'No requests tracked!' unless request.requested?
            return if request.any_valid_request?

            "All requests invalid! (#{request.last_error_message.inspect})"
          end

          def explain_unfinished_response(response, request_made: false)
            unless response.responded?
              return request_made ? 'No matching response tracked!' : 'No responses tracked!'
            end

            "All responses invalid! (#{response.last_error_message.inspect})" unless response.any_valid_response?
          end

          private

          def uncovered_responses?(route)
            any_request_made?(route) && route.tracked_responses.any? { |r| !r.finished? }
          end

          def uncovered_query_parameters?(route)
            route.query_parameter_coverage && any_request_made?(route) &&
              route.tracked_query_parameters.any? { |p| !p.finished? }
          end
        end
      end
    end
  end
end
