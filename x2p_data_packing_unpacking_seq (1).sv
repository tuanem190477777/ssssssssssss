`ifndef X2P_DATA_PACKING_UNPACKING_SEQ_SV
`define X2P_DATA_PACKING_UNPACKING_SEQ_SV
class x2p_data_packing_unpacking_seq extends x2p_burst_seq_base;
  `uvm_object_utils(x2p_data_packing_unpacking_seq)
  function new(string name = "x2p_data_packing_unpacking_seq");
    super.new(name);
  endfunction
  protected virtual task run_scenario();
    write_then_read(access_addr + 8 * $urandom_range(127, 0), 8, INCR, 1, $urandom, $urandom);
  endtask
endclass
`endif
