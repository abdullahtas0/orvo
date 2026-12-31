import 'package:bloc/bloc.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';

import '../spec.dart';

typedef _State = ({bool paying, String? receipt, Object? error});

class _PayBloc extends Bloc<int, _State> {
  _PayBloc(PayApi api) : super((paying: false, receipt: null, error: null)) {
    on<int>((cents, emit) async {
      emit((paying: true, receipt: null, error: null));
      try {
        final receipt = await api.pay(cents);
        emit((paying: false, receipt: receipt, error: null));
      } on Object catch (error) {
        emit((paying: false, receipt: null, error: error));
      }
    }, transformer: droppable());
  }
}

PayFeature createFeature(PayApi api) => _Pay(api);

class _Pay implements PayFeature {
  _Pay(PayApi api) : _bloc = _PayBloc(api);

  final _PayBloc _bloc;

  @override
  void tapPay(int cents) => _bloc.add(cents);

  @override
  bool get paying => _bloc.state.paying;

  @override
  String? get receipt => _bloc.state.receipt;

  @override
  Object? get error => _bloc.state.error;

  @override
  Future<void> dispose() => _bloc.close();
}
