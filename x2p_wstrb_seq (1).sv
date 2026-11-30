`ifndef X2P_WSTRB_SEQ_SV
`define X2P_WSTRB_SEQ_SV
class x2p_wstrb_seq extends x2p_burst_seq_base;
  `uvm_object_utils(x2p_wstrb_seq)
  function new(string name = "x2p_wstrb_seq");
    super.new(name);
  endfunction
  protected virtual task run_scenario();
    data_t payload[] = new[1];
    strobe_t strobes[] = new[1];
    strobe_t masks[$] = '{8'hff, 8'h81, 8'h55, 8'h00};
    bit [31:0] word_addr;
    word_addr = access_addr + 8 * $urandom_range(127, 0);
    for (int lane = 0; lane < 8; lane++)
      masks.push_back(8'h01 << lane);
    masks.shuffle();
    for (int bytes = 1; bytes <= 4; bytes *= 2)
      for (int offset = 0; offset < 8; offset += bytes) begin
        data_t initial_data;
        initial_data = {$urandom, $urandom};
        payload[0] = initial_data;
        strobes[0] = '1;
        write_words(word_addr, 8, INCR, $urandom, payload, strobes);
        strobes[0] = (1 << bytes) - 1;
        payload[0] = (~initial_data >> (8*offset)) & ((64'h1 << (8*bytes)) - 1);
        write_words(word_addr + offset, bytes, INCR, $urandom, payload, strobes);
        read_words(word_addr + offset, bytes, INCR, 1, $urandom);
        read_words(word_addr, 8, INCR, 1, $urandom);
      end
    foreach (masks[i]) begin
      payload[0] = {$urandom, $urandom};
      strobes[0] = '1;
      write_words(word_addr, 8, INCR, $urandom, payload, strobes);
      payload[0] = ~payload[0];
      strobes[0] = masks[i];
      write_words(word_addr, 8, INCR, $urandom, payload, strobes);
      read_words(word_addr, 8, INCR, 1, $urandom);
    end
  endtask
endclass
`endif
