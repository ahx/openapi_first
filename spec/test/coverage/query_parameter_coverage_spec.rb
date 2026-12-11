# frozen_string_literal: true

RSpec.describe(OpenapiFirst::Test::Coverage::Plan) do
  describe('query parameter coverage') do
    let(:spec) do
      {
        'openapi' => '3.1.0',
        'paths' => {
          '/items/{id}' => {
            'parameters' => [
              {
                'name' => 'id',
                'in' => 'path',
                'required' => true,
                'schema' => { 'type' => 'integer' }
              }
            ],
            'get' => {
              'parameters' => [
                {
                  'name' => 'sort',
                  'in' => 'query',
                  'schema' => { 'type' => 'string', 'enum' => %w[asc desc] }
                },
                {
                  'name' => 'filter',
                  'in' => 'query',
                  'style' => 'deepObject',
                  'explode' => true,
                  'schema' => {
                    'type' => 'object',
                    'properties' => { 'name' => { 'type' => 'string' } }
                  }
                },
                {
                  'name' => 'legacy',
                  'in' => 'query',
                  'deprecated' => true,
                  'schema' => { 'type' => 'string' }
                },
                {
                  'name' => 'X-Trace',
                  'in' => 'header',
                  'schema' => { 'type' => 'string' }
                }
              ],
              'responses' => {
                '200' => { 'description' => 'ok' }
              }
            },
            'post' => {
              'parameters' => [
                {
                  'name' => 'dry_run',
                  'in' => 'query',
                  'required' => true,
                  'schema' => { 'type' => 'boolean' }
                }
              ],
              'requestBody' => {
                'content' => {
                  'application/json' => { 'schema' => { 'type' => 'object' } },
                  'text/plain' => { 'schema' => { 'type' => 'string' } }
                }
              },
              'responses' => {
                '201' => { 'description' => 'created' }
              }
            }
          }
        }
      }
    end

    let(:oad) { OpenapiFirst.parse(spec, filepath: 'items.yaml') }
    let(:plan) { described_class.for(oad, query_parameter_coverage: true) }
    let(:get_route) { plan.routes.find { |r| r.request_method == 'GET' } }
    let(:post_route) { plan.routes.find { |r| r.request_method == 'POST' } }

    def covered_request_for(path, method: 'GET', headers: {}, input: nil)
      env = Rack::MockRequest.env_for(path, { method: method, input: input }.merge(headers))
      validated = oad.validate_request(Rack::Request.new(env))
      OpenapiFirst::Test::Coverage::CoveredRequest.new(
        key: validated.request_definition.key,
        error: validated.error,
        query_parameters: validated.parsed_query.keys
      )
    end

    def covered_response_for(path, method: 'GET', status: 200)
      req = Rack::Request.new(Rack::MockRequest.env_for(path, method: method))
      res = Rack::Response.new([], status)
      validated = oad.validate_response(req, res)
      OpenapiFirst::Test::Coverage::CoveredResponse.new(
        key: validated.response_definition.key,
        error: validated.error
      )
    end

    it('lists only defined query parameters on the route with their metadata') do
      params = get_route.query_parameters

      expect(params.map(&:name)).to(eq(%w[sort filter legacy]))
      expect(params.map(&:required?)).to(eq([false, false, false]))
      expect(params.map(&:deprecated?)).to(eq([false, false, true]))
      expect(params).to(all(have_attributes(finished?: false, skipped?: false)))

      expect(post_route.query_parameters.map(&:name)).to(eq(%w[dry_run]))
      expect(post_route.query_parameters.first).to(have_attributes(required?: true, deprecated?: false))
    end

    it('tracks query parameters exercised by valid requests, including deepObject params') do
      plan.track_request(covered_request_for('/items/1?sort=asc&filter[name]=widget'))

      params_by_name = get_route.query_parameters.to_h { |p| [p.name, p] }
      expect(params_by_name['sort']).to(be_finished)
      expect(params_by_name['filter']).to(be_finished)
      expect(params_by_name['legacy']).not_to(be_finished)
    end

    it('does not mark query parameters as finished on invalid requests') do
      plan.track_request(covered_request_for('/items/1?sort=invalid'))
      plan.track_request(covered_request_for('/items/not-an-int?sort=asc'))

      expect(get_route.query_parameters).to(all(have_attributes(finished?: false)))
    end

    it('shares query parameter coverage across multiple request content types on a route') do
      plan.track_request(
        covered_request_for(
          '/items/1?dry_run=true',
          method: 'POST',
          headers: { 'CONTENT_TYPE' => 'application/json' },
          input: '{}'
        )
      )

      expect(post_route.query_parameters.first).to(be_finished)
    end

    it('counts query parameters in route.finished?, plan.done?, and plan.coverage') do
      plan.track_request(covered_request_for('/items/1'))
      plan.track_response(covered_response_for('/items/1', status: 200))

      expect(get_route).not_to(be_finished)
      expect(plan).not_to(be_done)

      plan.track_request(covered_request_for('/items/1?sort=asc&filter[name]=widget&legacy=1'))

      expect(get_route).to(be_finished)
      expect(get_route.tracked_query_parameters.count(&:finished?)).to(eq(3))
    end

    it('marks query parameters as skipped and does not track them when the route is skipped') do
      skipped_plan = described_class.for(oad, skip_route: ->(_path, method) { method == 'GET' }, query_parameter_coverage: true)
      skipped_route = skipped_plan.routes.find { |r| r.request_method == 'GET' }

      skipped_plan.track_request(covered_request_for('/items/1?sort=asc'))

      expect(skipped_route.query_parameters).to(all(have_attributes(skipped?: true, finished?: false)))
      expect(skipped_route.tracked_query_parameters).to(be_empty)
    end

    it('reports covered, uncovered, and skipped query parameters in TerminalReporter') do
      plan_with_skip = described_class.for(oad, skip_route: ->(_path, method) { method == 'POST' },
                                                query_parameter_coverage: true)
      plan_with_skip.track_request(covered_request_for('/items/1?sort=asc'))
      result = OpenapiFirst::Test::Coverage::Result.new(plans: [plan_with_skip], coverage: plan_with_skip.coverage)

      output = StringIO.new
      logger = Logger.new(output)
      OpenapiFirst::Test::Coverage::TerminalReporter.new(verbose: false, logger: logger).report(result)
      expect(output.string).to(include('?filter'))
      expect(output.string).to(include('Not covered!'))
      expect(output.string).not_to(include('?sort'))
      expect(output.string).not_to(include('?dry_run'))

      verbose_output = StringIO.new
      verbose_logger = Logger.new(verbose_output)
      OpenapiFirst::Test::Coverage::TerminalReporter.new(verbose: true, logger: verbose_logger).report(result)
      expect(verbose_output.string).to(include('?sort'))
      expect(verbose_output.string).to(include('?filter'))
      expect(verbose_output.string).to(include('?dry_run'))
      expect(verbose_output.string).to(include('Skipped!'))
    end

    it('does not print query parameters of a route that was never requested') do
      plan.track_request(covered_request_for('/items/1?dry_run=true', method: 'POST', headers: { 'CONTENT_TYPE' => 'application/json' }, input: '{}'))
      result = OpenapiFirst::Test::Coverage::Result.new(plans: [plan], coverage: plan.coverage)

      [false, true].each do |verbose|
        output = StringIO.new
        OpenapiFirst::Test::Coverage::TerminalReporter.new(verbose:, focused: false, logger: Logger.new(output)).report(result)
        expect(output.string).to(include('❌ GET /items/{id}'))
        expect(output.string).not_to(match(/\?(sort|filter|legacy)/))
      end
    end

    context('when query_parameter_coverage is off') do
      let(:plan) { described_class.for(oad, skip_route: ->(_path, method) { method == 'POST' }) }

      it('still lists and tracks query parameters') do
        plan.track_request(covered_request_for('/items/1?sort=asc'))

        expect(get_route.query_parameters.map(&:name)).to(eq(%w[sort filter legacy]))
        expect(get_route.query_parameters.find { _1.name == 'sort' }).to(be_finished)
      end

      it('leaves them out of plan.tasks, route.finished? and plan.done?') do
        plan.track_request(covered_request_for('/items/1'))
        plan.track_response(covered_response_for('/items/1', status: 200))

        expect(plan.tasks.grep(OpenapiFirst::Test::Coverage::QueryParameterTask)).to(be_empty)
        expect(get_route).to(be_finished)
        expect(plan).to(be_done)
        expect(plan.coverage).to(eq(100))
      end

      it('prints uncovered query parameters as a note, not as an error') do
        plan.track_request(covered_request_for('/items/1?sort=asc'))
        result = OpenapiFirst::Test::Coverage::Result.new(plans: [plan], coverage: plan.coverage)

        output = StringIO.new
        OpenapiFirst::Test::Coverage::TerminalReporter.new(verbose: false, logger: Logger.new(output)).report(result)

        expect(output.string).to(include('  ?filter – Not covered'))
        expect(output.string).not_to(include('Not covered!'))
        expect(output.string).not_to(include('❌ ?'))
      end
    end

    context('with a query parameter that has a default') do
      let(:spec) do
        {
          'openapi' => '3.1.0',
          'paths' => {
            '/items' => {
              'get' => {
                'parameters' => [
                  { 'name' => 'page', 'in' => 'query', 'schema' => { 'type' => 'integer', 'default' => 1 } }
                ],
                'responses' => { '200' => { 'description' => 'ok' } }
              }
            }
          }
        }
      end

      it('counts the parameter as covered by any valid request') do
        plan.track_request(covered_request_for('/items'))

        expect(get_route.query_parameters.first).to(be_finished)
      end
    end
  end
end
