`ifndef X2P_ID_ASSOC_SEQ_SV
`define X2P_ID_ASSOC_SEQ_SV

// A child issues exactly one request. Concurrent children have independent
// req/rsp handles and UVM response queues, even when their AXI IDs match.
class x2p_id_assoc_one_req extends x2p_burst_seq_base;
  `uvm_object_utils(x2p_id_assoc_one_req)

  bit is_write;
  bit [7:0] bus_id;
  bit [31:0] word_data;

  function new(string name = "x2p_id_assoc_one_req");
    super.new(name);
  endfunction

  virtual task body();
    data_t payload[];
    strobe_t strobes[];
    if (is_write) begin
      payload = new[1];
      strobes = new[1];
      payload[0] = {32'b0, word_data};
      strobes[0] = 8'h0F;
      write_words(access_addr, 4, INCR, bus_id, payload, strobes);
    end
    else
      read_words(access_addr, 4, INCR, 1, bus_id);
  endtask
endclass

class x2p_id_assoc_seq extends x2p_burst_seq_base;
  `uvm_object_utils(x2p_id_assoc_seq)
  localparam int REQUESTS_PER_SLAVE = 6;

  function new(string name = "x2p_id_assoc_seq");
    super.new(name);
  endfunction

  protected task issue_one(string label, bit wr, bit [31:0] addr,
                           bit [7:0] id, bit [31:0] value = 0);
    x2p_id_assoc_one_req child;
    child = x2p_id_assoc_one_req::type_id::create(label);
    child.is_write = wr;
    child.access_addr = addr;
    child.bus_id = id;
    child.word_data = value;
    child.response_timeout = response_timeout;
    child.start(m_sequencer, this);
  endtask

  protected virtual task run_scenario();
    // Both words use the lower four lanes. Their data is distinguishable.
    fork
      issue_one("write_a", 1, access_addr,     8'h21, 32'h1357_9BDF);
      issue_one("write_b", 1, access_addr + 8, 8'hE5, 32'h2468_ACE0);
    join

    // Both writes have responded. The two reads now reuse the same AXI ID.
    // Their ordering is determined by AR handshake order on the bus.
    fork
      issue_one("read_b", 0, access_addr + 8, 8'h42);
      issue_one("read_a", 0, access_addr,     8'h42);
    join

    issue_one("rewrite_b", 1, access_addr + 8, 8'h21, 32'hCAFE_0123);
    issue_one("readback_b", 0, access_addr + 8, 8'hA6);
  endtask
endclass

`endif
