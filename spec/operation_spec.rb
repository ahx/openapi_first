# frozen_string_literal: true

RSpec.describe OpenapiFirst::Operation do
  subject(:operation) { definition.operation('createPet') }

  let(:definition) do
    OpenapiFirst.parse({
                         'openapi' => '3.1.0',
                         'info' => { 'title' => 'Pets', 'version' => '1' },
                         'paths' => {
                           '/pets' => {
                             'post' => {
                               'operationId' => 'createPet',
                               'summary' => 'Create a pet',
                               'x-foo' => 'bar',
                               'requestBody' => {
                                 'required' => true,
                                 'content' => {
                                   'application/json' => { 'schema' => { 'type' => 'object' } },
                                   'text/plain' => { 'schema' => { 'type' => 'string' } }
                                 }
                               },
                               'responses' => {
                                 '201' => { 'description' => 'Created',
                                            'content' => { 'application/json' => { 'schema' => {} } } },
                                 '400' => { 'description' => 'Bad request' }
                               }
                             }
                           }
                         }
                       })
  end

  it 'has the operationId' do
    expect(operation.operation_id).to eq('createPet')
  end

  it 'has the path template' do
    expect(operation.path).to eq('/pets')
  end

  it 'has the uppercase request method' do
    expect(operation.request_method).to eq('POST')
  end

  it 'has one request definition per content type' do
    expect(operation.requests.map(&:content_type)).to eq(['application/json', 'text/plain'])
  end

  it 'is the operation of each of its request definitions' do
    expect(operation.requests.map(&:operation)).to all(be(operation))
  end

  it 'has the response definitions' do
    expect(operation.responses.map { [_1.status, _1.content_type] }).to eq([['201', 'application/json'], ['400', nil]])
  end

  it 'reads fields of the operation object' do
    expect(operation['x-foo']).to eq('bar')
  end

  it 'digs into the operation object' do
    expect(operation.dig('requestBody', 'required')).to be(true)
  end

  it 'fetches fields of the operation object' do
    expect(operation.fetch('summary')).to eq('Create a pet')
  end

  it 'tells whether the operation object has a field' do
    expect([operation.key?('summary'), operation.key?('security')]).to eq([true, false])
  end

  it 'is frozen' do
    expect(operation).to be_frozen
  end

  it 'shows request method, path and operationId when inspected' do
    expect(operation.inspect).to eq('#<OpenapiFirst::Operation POST /pets (createPet)>')
  end
end
