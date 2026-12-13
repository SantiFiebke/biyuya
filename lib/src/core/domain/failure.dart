/// Contrato común de los failures tipados de la app.
///
/// Cada módulo define su propio failure concreto. Esta interfaz unifica el
/// contrato para que el código genérico pueda tratar cualquier failure sin
/// conocer el tipo específico.
abstract interface class Failure {
  String get message;
}
